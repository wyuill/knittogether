#' Tidy converted Markdown for Quarto
#'
#' @description
#' Fixes things that Word and PowerPoint leave behind after [convert_markdown()], so the Markdown works in Quarto.
#' Each fix is optional:
#'
#' * removes stray escaping from citations,
#' * moves headings down a level, for all headings or for PowerPoint slides under a section,
#' * turns draft blocks written by [replace_placeholders()] back into their placeholders, ready to fill again,
#' * removes Word styling and formatting from placeholders,
#' * accepts or rejects tracked changes kept by `convert_markdown(track_changes = "all")`.
#'
#' Each fix works on the whole file, including code chunks and inline code, so a placeholder, `\@` or CriticMarkup
#' written in code is changed too.
#'
#' @inheritParams replace_placeholders
#' @param markdown_file
#'    Path to the Markdown file to clean.
#' @param clean_citations
#'    Logical. If `TRUE`, remove the backslashes Pandoc adds to citations, so `\[@key\]` becomes `[@key]` and
#'    `\@key` becomes `@key`. Escaped brackets that don't contain a citation are left alone. Defaults to `FALSE`.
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
#'    Logical. If `TRUE`, move each heading that has body text under it down one level (to a maximum of 6). For
#'    slides, this keeps Section Header slides at the top level and puts the slides beneath them. Defaults to
#'    `FALSE`.
#' @param heading_offset
#'    Logical. If `TRUE`, move every heading down one level (to a maximum of 6), so a Word "Heading 1" doesn't
#'    become the page title in HTML. Applied after `pptx_section_offset`. Defaults to `FALSE`.
#' @param clear_draft
#'    Logical. If `TRUE`, replace each draft block with the placeholder it was filled from, ready for
#'    [replace_placeholders()] to fill again. `placeholder_prefix` must match the one used to fill the draft:
#'    otherwise no placeholder is found and the draft content is removed with nothing to refill. Defaults to
#'    `FALSE`.
#' @param on_problem
#'    What to do when `clear_draft = TRUE` finds a broken draft block (the problems [check_markers()] reports: a
#'    start with no end, an end with no start, a nested start, or a block whose marker was deleted):
#'    * `"error"` (the default) stops and writes nothing, naming each broken block.
#'    * `"warn"` warns, then clears the blocks that can be cleared. A block with no end, and everything after it, is
#'      left as it is; a block with no marker is removed.
#' @param clear_placeholder_styling
#'    Logical. If `TRUE` (the default), remove the Word style and any bold, italic, superscript or subscript from
#'    placeholders, so `[placeholder_total]{custom-style="PlaceholderMarker"}` becomes `placeholder_total`. Only
#'    placeholders are changed.
#' @param output_file
#'    Path to write the result to, leaving `markdown_file` unchanged. Defaults to `NULL`, which overwrites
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
	clean_citations = FALSE,
	criticmarkup = c("keep", "accept", "reject"),
	pptx_section_offset = FALSE,
	heading_offset = FALSE,
	clear_draft = FALSE,
	on_problem = c("error", "warn"),
	draft_mode_prefix = "DRAFT_CONTENT_START",
	draft_mode_suffix = "DRAFT_CONTENT_END",
	clear_placeholder_styling = TRUE,
	placeholder_prefix = "placeholder_",
	output_file = NULL,
	overwrite = TRUE
) {
	criticmarkup <- match.arg(criticmarkup)
	on_problem <- match.arg(on_problem)

	.check_file(markdown_file)
	text <- readLines(markdown_file, warn = FALSE)

	# Tracked changes first, so the other steps see the text that will be kept
	if (!identical(criticmarkup, "keep")) {
		text <- .resolve_criticmarkup(text, criticmarkup)
	}

	if (isTRUE(clear_draft)) {
		# Broken draft blocks are found first: clearing them would lose R output or the writer's text without a trace,
		# so by default nothing is written until they are fixed
		problems <- .draft_problems(text, placeholder_prefix, draft_mode_prefix, draft_mode_suffix)
		.report_draft_problems(problems, markdown_file, on_problem)
		# Problems already reported above aren't warned about a second time
		text <- .clear_draft_stream(text, draft_mode_prefix, draft_mode_suffix, placeholder_prefix, warn = !length(problems))
	}

	if (isTRUE(clear_placeholder_styling)) {
		text <- .clear_placeholder_styling(text, placeholder_prefix)
	}

	if (isTRUE(clean_citations)) {
		text <- gsub("\\\\@", "@", text)
		# Only escaped brackets around a citation, e.g. \[@key\] or \[see @key, p. 3\]
		text <- gsub("\\\\\\[([^]\\[\n]*@[^]\\[\n]*?)\\\\\\]", "[\\1]", text, perl = TRUE)
	}

	if (isTRUE(pptx_section_offset)) {
		text <- .deepen_headings(text, .headings_with_body(text))
	}

	if (isTRUE(heading_offset)) {
		# Only real headings (a space after the hashes, outside code and YAML), so `#| echo: false` and R comments
		# are never changed
		text <- .deepen_headings(text, which(.is_heading_line(text)))
	}

	destination <- output_file %||% markdown_file
	check_overwrite(destination, overwrite)
	writeLines(text, destination)
	invisible(text)
}

#' Stop or warn about broken draft blocks (internal)
#'
#' @param problems The messages from `.draft_problems()`.
#' @keywords internal
#' @noRd
.report_draft_problems <- function(problems, markdown_file, on_problem) {
	if (!length(problems)) {
		return(invisible())
	}
	msg <- c("Found {length(problems)} broken draft block{?s} in {.file {markdown_file}}:", problems)
	if (identical(on_problem, "warn")) {
		cli::cli_warn(c(msg, "i" = "Cleared what could be cleared; the rest was left as it was."))
		return(invisible())
	}
	cli::cli_abort(
		c(
			msg,
			"i" = "Nothing was written. Fix the blocks in the Word document or the Markdown, then clean again.",
			">" = "{.fn validation_report} shows each placeholder in context. Use {.code on_problem = \"warn\"} to clear what can be cleared anyway."
		),
		class = "knittogether_error",
		call = rlang::caller_env()
	)
}

#' Remove Word styling and formatting from placeholders (internal)
#'
#' Only spans whose whole content is a placeholder are touched: `[token]{custom-style="..."}` and bare `[token]`
#' become `token`. Other styled spans, and white space elsewhere (list indents, code, tables, hard line breaks), are
#' left alone.
#'
#' @keywords internal
#' @noRd
.clear_placeholder_styling <- function(text, placeholder_prefix) {
	token <- .token_pattern(placeholder_prefix)
	# Word formatting (superscript ^, subscript ~, bold **, italic *) applied to a placeholder wraps it in the output,
	# e.g. ^placeholder_content_x^ or **[placeholder_content_x]{...}**. Formatting tight against the token is removed
	# so it isn't applied to the code output.
	formatting <- "[\\^~*]+"
	# The example template brackets placeholders with U+27E6 / U+27E7 (see inst/extdata), and the formatting can sit
	# outside or inside those brackets, so both are allowed here.
	wrapped_bare <- paste0("(?<![\\^~*])(", formatting, ")\u27E6?(", token, ")\u27E7?\\1(?![\\^~*])")
	wrapped_span <- paste0("(?<![\\^~*])(", formatting, ")(\\[\\s*", token, "\\s*\\](?:\\{[^}]*\\})?)\\1(?![\\^~*])")
	text <- gsub(wrapped_bare, "\\2", text, perl = TRUE)
	text <- gsub(wrapped_span, "\\2", text, perl = TRUE)
	# Bracket characters the template puts around a placeholder are authoring aids, not content
	text <- gsub(paste0("\u27E6\\s*(", token, ")\\s*\u27E7?"), "\\1", text, perl = TRUE)
	text <- gsub(paste0("(", token, ")\\s*\u27E7"), "\\1", text, perl = TRUE)

	styled_pattern <- paste0("\\[\\s*(", token, ")\\s*\\]\\{\\s*custom-style\\s*=\\s*\"[^\"]+\"\\s*\\}")
	# Not when followed by ( { or [, where the brackets are a link or a span with other attributes
	bare_pattern <- paste0("\\[\\s*(", token, ")\\s*\\](?![({\\[])")
	text <- gsub(styled_pattern, "\\1", text, perl = TRUE)
	gsub(bare_pattern, "\\1", text, perl = TRUE)
}

#' Headings that have body text before the next heading (internal)
#'
#' In converted PowerPoint, a Section Header slide is a heading followed straight away by the next slide's heading,
#' while an ordinary slide's heading has content under it. Moving only the latter down a level puts the slides inside
#' their sections.
#'
#' @return Line numbers.
#' @keywords internal
#' @noRd
.headings_with_body <- function(text) {
	is_heading <- .is_heading_line(text)
	headings <- which(is_heading)
	non_empty <- which(nzchar(trimws(text)))
	# The first non-empty line after each heading
	next_line <- non_empty[findInterval(headings, non_empty) + 1L]
	headings[!is.na(next_line) & !is_heading[next_line]]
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

#' Extract the first placeholder token (internal)
#'
#' @param x A character string to scan.
#' @param placeholder_prefix Placeholder prefix to match.
#' @return The first match of `<placeholder_prefix>[A-Za-z0-9_]+` or `NA_character_` if none.
#' @keywords internal
#' @noRd
.extract_placeholder <- function(x, placeholder_prefix = "placeholder_") {
	m <- regexpr(.token_pattern(placeholder_prefix), x, perl = TRUE)
	if (m[1] == -1) {
		return(NA_character_)
	}
	regmatches(x, m)
}

#' Clear draft blocks across the entire text stream (internal)
#'
#' Treats the input as a single stream (joined by `\n`) and repeatedly replaces `prefix ... suffix` spans with the
#' extracted placeholder. Works across line breaks and preserves surrounding text, including punctuation after the suffix.
#'
#' @param lines Character vector of lines.
#' @param draft_mode_prefix Start marker (plain string).
#' @param draft_mode_suffix End marker (plain string).
#' @param placeholder_prefix Placeholder prefix to preserve when clearing draft blocks.
#' @return Character vector of cleaned lines.
#' @keywords internal
#' @noRd
.clear_draft_stream <- function(
	lines,
	draft_mode_prefix,
	draft_mode_suffix,
	placeholder_prefix = "placeholder_",
	warn = TRUE
) {
	txt <- paste(lines, collapse = "\n")

	repeat {
		s_pos <- regexpr(draft_mode_prefix, txt, fixed = TRUE)
		if (s_pos[1] == -1) {
			break
		}

		# split around the first prefix
		start <- s_pos[1]
		plen <- attr(s_pos, "match.length")
		before <- substr(txt, 1L, start - 1L)
		after_start <- substr(txt, start + plen, nchar(txt))

		# find the first suffix AFTER the prefix
		e_pos <- regexpr(draft_mode_suffix, after_start, fixed = TRUE)
		if (e_pos[1] == -1) {
			# Malformed (no closing suffix): leave the rest of the text as it is, but say so (unless the caller has)
			if (warn) {
				cli::cli_warn(c(
					"!" = "A draft block has {.val {draft_mode_prefix}} but no {.val {draft_mode_suffix}} after it.",
					"i" = "That block and everything after it were left unchanged.",
					">" = "Run {.fn check_markers} on the file to find the problem."
				))
			}
			break
		}

		# content between prefix and suffix (may contain newlines)
		between <- substr(after_start, 1L, e_pos[1] - 1L)
		placeholder <- .extract_placeholder(between, placeholder_prefix = placeholder_prefix)
		if (is.na(placeholder)) {
			placeholder <- ""
		}

		# trailing content after suffix
		tail <- substr(after_start, e_pos[1] + attr(e_pos, "match.length"), nchar(after_start))

		# rebuild stream and continue
		txt <- paste0(before, placeholder, tail)
	}

	.split_lines(txt)
}

#' Accept or reject CriticMarkup (internal)
#'
#' Resolves the CriticMarkup written by `convert_markdown(track_changes = "all")`. Works on the whole text, so a
#' change can span line breaks.
#'
#' @param lines Character vector of lines.
#' @param action `"accept"` or `"reject"`.
#' @return Character vector of lines.
#' @keywords internal
#' @noRd
.resolve_criticmarkup <- function(lines, action = c("accept", "reject")) {
	action <- match.arg(action)
	txt <- paste(lines, collapse = "\n")
	accept <- identical(action, "accept")

	# Comments first: {==text==}{>>comment<<} keeps the text, and a lone {>>comment<<} is removed
	txt <- gsub("(?s)\\{>>.*?<<\\}", "", txt, perl = TRUE)
	txt <- gsub("(?s)\\{==(.*?)==\\}", "\\1", txt, perl = TRUE)
	# Substitutions: {~~old~>new~~}
	txt <- gsub("(?s)\\{~~(.*?)~>(.*?)~~\\}", if (accept) "\\2" else "\\1", txt, perl = TRUE)
	# Insertions and deletions
	txt <- gsub("(?s)\\{\\+\\+(.*?)\\+\\+\\}", if (accept) "\\1" else "", txt, perl = TRUE)
	txt <- gsub("(?s)\\{--(.*?)--\\}", if (accept) "" else "\\1", txt, perl = TRUE)

	.split_lines(txt)
}
