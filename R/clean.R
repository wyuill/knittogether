#' Tidy converted Markdown for Quarto
#'
#' @description
#' Fixes what Word and PowerPoint leave behind after [convert_markdown()], so the Markdown works in Quarto. Each fix
#' is optional, and they run in this order:
#'
#' 1. Accept or reject tracked changes kept by `convert_markdown(track_changes = "all")`.
#' 2. Remove Word styling and formatting from placeholders and draft fences.
#' 3. Turn draft blocks written by [replace_placeholders()] back into their placeholders, ready to fill again.
#' 4. Remove the escaping Pandoc adds to citations.
#' 5. Move headings down a level: all of them, or only PowerPoint slides under a section.
#'
#' The first four fixes work on the whole file, including code chunks and inline code, so a placeholder, `\@` or
#' CriticMarkup written in code is changed too. The heading fixes skip code and YAML, so `# comments` and `#|`
#' options are never moved.
#'
#' @inheritParams replace_placeholders
#' @param markdown_file
#'    Path to the Markdown file to clean.
#' @param clean_citations
#'    Logical. If `TRUE`, remove the backslashes Pandoc adds to citations, so `\[@key\]` becomes `[@key]` and
#'    `\@key` becomes `@key`. Escaped brackets that don't contain a citation are left alone. Defaults to `TRUE`. Left escaped,
#'    a citation is read as plain text inside brackets, so a numbered style renders it as `[[1]]`.
#' @param criticmarkup
#'    What to do with [CriticMarkup](https://fletcher.github.io/MultiMarkdown-6/syntax/critic.html), the tracked
#'    changes and comments written by `convert_markdown(track_changes = "all")`:
#'    * `"keep"` (the default) leaves it in place for review.
#'    * `"accept"` applies every change: `{++added++}` is kept, `{--deleted--}` is removed and `{~~old~>new~~}`
#'      becomes `new`.
#'    * `"reject"` undoes every change: `{++added++}` is removed, `{--deleted--}` is kept and `{~~old~>new~~}`
#'      becomes `old`.
#'
#'    With `"accept"` or `"reject"`, comments (`{>>...<<}`) are removed and highlighted text (`{==...==}`) is kept.
#' @param pptx_section_offset
#'    Logical. If `TRUE`, move each heading that has text under it down one level, up to level 6. In a converted
#'    PowerPoint file, that leaves Section Header slides at the top level and puts the slides under them. Defaults
#'    to `FALSE`.
#' @param heading_offset
#'    Logical. If `TRUE`, move every heading down one level, up to level 6, so a Word "Heading 1" doesn't become the
#'    page title in HTML. Applied after `pptx_section_offset`. Defaults to `FALSE`.
#' @param clear_draft
#'    Logical. If `TRUE`, replace each draft block, `placeholder_start_x ... placeholder_end_x`, with its placeholder
#'    `placeholder_x`, ready for [replace_placeholders()] to fill again. `placeholder_prefix` must be the one the
#'    draft was filled with. Draft blocks written by earlier versions of knittogether, `DRAFT_CONTENT_START ...
#'    DRAFT_CONTENT_END` with a marker inside, are cleared too. Defaults to `FALSE`.
#' @param on_problem
#'    What to do when `clear_draft = TRUE` finds a broken draft block. A block is broken if it has a start fence with
#'    no end, an end fence with no start, a second start inside it, or an end fence for another placeholder.
#'    [check_drafts()] finds the same problems.
#'    * `"error"` (the default) stops and writes nothing, naming each broken block.
#'    * `"warn"` warns, then clears the blocks that can be cleared. A broken block is left as it is: one with no end
#'      along with everything after it.
#' @param clear_placeholder_styling
#'    Logical. If `TRUE` (the default), remove the Word style and any bold, italic, superscript or subscript from
#'    placeholders and draft fences, so `[placeholder_total]{custom-style="MyStyle"}` or highlighted
#'    `[placeholder_total]{.mark}` becomes `placeholder_total`. Only placeholders and fences are changed. With `FALSE`, a styled draft block is cleared to
#'    its placeholder in the same style.
#' @param markdown_output
#'    Where to write the result, leaving `markdown_file` unchanged. Defaults to `NULL`, which writes over
#'    `markdown_file`.
#'
#' @examples
#' \dontrun{
#' # After converting a Word document for the first time
#' clean_markdown(
#'   "draft.md",
#'   placeholder_prefix = "placeholder_",
#'   heading_offset = TRUE,
#'   clean_citations = TRUE
#' )
#'
#' # After the writer has edited a filled draft
#' clean_markdown(
#'   "draft.md",
#'   placeholder_prefix = "placeholder_",
#'   clear_draft = TRUE
#' )
#'
#' # After reviewing the writer's tracked changes
#' clean_markdown("draft.md", criticmarkup = "accept")
#' }
#'
#' @return The cleaned lines, invisibly.
#' @family workflow
#' @export
clean_markdown <- function(
	markdown_file,
	clean_citations = TRUE,
	criticmarkup = c("keep", "accept", "reject"),
	pptx_section_offset = FALSE,
	heading_offset = FALSE,
	clear_draft = FALSE,
	on_problem = c("error", "warn"),
	clear_placeholder_styling = TRUE,
	placeholder_prefix = "placeholder_",
	markdown_output = NULL
) {
	criticmarkup <- match.arg(criticmarkup)
	on_problem <- match.arg(on_problem)

	.check_file(markdown_file)
	text <- readLines(markdown_file, warn = FALSE)

	# Tracked changes first, so the other steps see the text that will be kept. They work on the whole text, as a
	# change can span line breaks.
	if (!identical(criticmarkup, "keep")) {
		accept <- identical(criticmarkup, "accept")
		txt <- paste(text, collapse = "\n")
		# Comments: {==text==}{>>comment<<} keeps the text, and a lone {>>comment<<} is removed
		txt <- gsub("(?s)\\{>>.*?<<\\}", "", txt, perl = TRUE)
		txt <- gsub("(?s)\\{==(.*?)==\\}", "\\1", txt, perl = TRUE)
		# Substitutions {~~old~>new~~}, insertions {++new++} and deletions {--old--}
		txt <- gsub("(?s)\\{~~(.*?)~>(.*?)~~\\}", if (accept) "\\2" else "\\1", txt, perl = TRUE)
		txt <- gsub("(?s)\\{\\+\\+(.*?)\\+\\+\\}", if (accept) "\\1" else "", txt, perl = TRUE)
		txt <- gsub("(?s)\\{--(.*?)--\\}", if (accept) "" else "\\1", txt, perl = TRUE)
		text <- .split_lines(txt)
	}

	# Styling is removed before draft blocks are cleared, so formatting on a fence doesn't stay behind. Styling left
	# around a placeholder would end up around its R output when it's filled, so a chunk could come out in superscript
	# or inside a Word style span. Only brackets holding nothing but a placeholder or fence are changed. Other styled
	# text is left alone, and so is white space, which can matter in lists, code, tables and line breaks.
	if (isTRUE(clear_placeholder_styling)) {
		text <- .strip_placeholder_styling(text, placeholder_prefix)
	}

	if (isTRUE(clear_draft)) {
		# Look for broken blocks first. Clearing one could lose R output or the writer's text without a trace, so by
		# default nothing is written until they're fixed.
		problems <- .draft_problems(text, placeholder_prefix)
		if (length(problems)) {
			msg <- c("Found {length(problems)} broken draft block{?s} in {.file {markdown_file}}:", problems)
			if (identical(on_problem, "error")) {
				cli::cli_abort(
					c(
						msg,
						"i" = "Nothing was written. Fix the blocks in the Word document or the Markdown, then clean again.",
						">" = "{.fn validation_report} shows each placeholder in context. Use {.code on_problem = \"warn\"} to clear what can be cleared anyway."
					),
					class = "knittogether_error"
				)
			}
			cli::cli_warn(c(msg, "i" = "Cleared what could be cleared; the rest was left as it was."))
		}
		text <- .clear_draft_stream(text, placeholder_prefix, styling = isTRUE(clear_placeholder_styling))
	}

	if (isTRUE(clean_citations)) {
		text <- gsub("\\\\@", "@", text)
		# Only escaped brackets around a citation, such as \[@key\] or \[see @key, p. 3\]
		text <- gsub("\\\\\\[([^]\\[\n]*@[^]\\[\n]*?)\\\\\\]", "[\\1]", text, perl = TRUE)
	}

	if (isTRUE(pptx_section_offset)) {
		# In a converted PowerPoint file, a Section Header slide is a heading followed straight away by the next slide's
		# heading. An ordinary slide's heading has content under it. Moving only the ordinary slides down a level puts
		# them inside their sections.
		is_heading <- .is_heading_line(text)
		headings <- which(is_heading)
		non_empty <- which(nzchar(trimws(text)))
		next_line <- non_empty[findInterval(headings, non_empty) + 1L]
		text <- .deepen_headings(text, headings[!is.na(next_line) & !is_heading[next_line]])
	}

	if (isTRUE(heading_offset)) {
		# Only real headings (a space after the hashes, outside code and YAML), so `#| echo: false` and R comments
		# are never changed
		text <- .deepen_headings(text, which(.is_heading_line(text)))
	}

	destination <- markdown_output %||% markdown_file
	.warn_overwrite(markdown_output, markdown_file)
	writeLines(text, destination)
	invisible(text)
}

#' Move headings down a level, leaving level 6 as it is, since Markdown has no level 7 (internal)
#'
#' @param lines Line numbers of the headings to move.
#' @keywords internal
#' @noRd
.deepen_headings <- function(text, lines) {
	lines <- lines[!grepl("^#{6}", text[lines])]
	text[lines] <- paste0("#", text[lines])
	text
}

#' Remove Word styling and formatting from placeholders and draft fences (internal)
#'
#' Used by [clean_markdown()], and by `.normalise_placeholders()` so every stage is read the same way.
#'
#' @param text Character vector of lines, or the whole text as one string.
#' @param placeholder_prefix As in [replace_placeholders()].
#' @return `text`, changed.
#' @keywords internal
#' @noRd
.strip_placeholder_styling <- function(text, placeholder_prefix) {
	placeholder_pattern <- .placeholder_pattern(placeholder_prefix)
	# Superscript (^), subscript (~), bold (**) or italic (*) put on a placeholder in Word comes out around it, as in
	# ^placeholder_x^ or **[placeholder_x]{...}**
	formatting <- "[\\^~*]+"
	# The example template puts ⟦ ⟧ brackets around placeholders (see inst/extdata), and the formatting can be
	# inside or outside them
	wrapped_bare <- paste0("(?<![\\^~*])(", formatting, ")\u27E6?(", placeholder_pattern, ")\u27E7?\\1(?![\\^~*])")
	wrapped_span <- paste0(
		"(?<![\\^~*])(",
		formatting,
		")(\\[\\s*",
		placeholder_pattern,
		"\\s*\\](?:\\{[^}\n]*\\})?)\\1(?![\\^~*])"
	)
	text <- gsub(wrapped_bare, "\\2", text, perl = TRUE)
	text <- gsub(wrapped_span, "\\2", text, perl = TRUE)
	# The ⟦ ⟧ brackets only help the writer spot placeholders, so they go too
	text <- gsub(paste0("\u27E6\\s*(", placeholder_pattern, ")\\s*\u27E7?"), "\\1", text, perl = TRUE)
	text <- gsub(paste0("(", placeholder_pattern, ")\\s*\u27E7"), "\\1", text, perl = TRUE)
	text <- gsub(.styled_placeholder_pattern(placeholder_prefix), "\\1", text, perl = TRUE)
	text
}

#' Regular expression for a placeholder or fence in brackets, with a Word style or highlighting (internal)
#'
#' `[placeholder_x]{custom-style="..."}`, `[placeholder_x]{.mark}` (Word highlighting) and `[placeholder_x]` all
#' match, with the placeholder as the first group. Brackets followed by `(` or `[` are a link, and attributes with an
#' `#id` are a bookmark that links may point to, so those don't match.
#' @keywords internal
#' @noRd
.styled_placeholder_pattern <- function(placeholder_prefix) {
	paste0("\\[\\s*(", .placeholder_pattern(placeholder_prefix), ")\\s*\\](?:\\{(?![^}\n]*#)[^}\n]*\\}|(?![({\\[]))")
}

