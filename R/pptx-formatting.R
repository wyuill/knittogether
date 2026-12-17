# Slide break ----
#' Start a new slide
#'
#' @description
#' Returns `---`, which starts a new slide, when the document is being rendered to PowerPoint. In every other
#' format, including Word and HTML, it returns nothing, so the same document can render to all of them. Use it in
#' inline code, `` `r slide_break()` ``, or as the `break_fun` of [auto_slide_break()].
#'
#' @return `"---"` in PowerPoint output, otherwise `NULL`.
#' @examples
#' # Outside a PowerPoint render this returns NULL
#' slide_break()
#' @family PowerPoint
#' @export
slide_break <- function() {
	if (is_pptx()) {
		"---"
	}
}

#' Break text into a new slide once, before a character limit
#'
#' @description
#' If `text` is longer than `limit` characters, adds one slide break at the best place before the limit. It looks,
#' in order, for a heading that starts a slide (level 1 or 2 by default), a heading that doesn't (level 3 to 6), the
#' end of a sentence, a paragraph break or a space, and takes the last one of the first kind it finds. It cuts at
#' `limit` only if it finds none. A heading at the very start of `text` is ignored, and a break never goes inside a
#' code block. [auto_slide_break()] repeats this until the whole text fits.
#'
#' @param text A single string of Markdown.
#' @param limit Maximum number of characters before a break. Defaults to 800.
#' @param break_fun A function that returns the slide break. Defaults to [slide_break()].
#' @param slide_levels Heading levels that already start a new slide. Defaults to `c(1, 2)`.
#'
#' @return `text`, with a slide break added if it was longer than `limit`. If `break_fun()` returns `NULL`, as
#'   [slide_break()] does outside PowerPoint, `text` is returned unchanged.
#' @examples
#' text <- paste(rep("A sentence of text.", 60), collapse = " ")
#' insert_slide_break(text, limit = 200, break_fun = function() "---")
#' @family PowerPoint
#' @export
insert_slide_break <- function(text, limit = 800, break_fun = slide_break, slide_levels = c(1, 2)) {
	if (nchar(text) <= limit) {
		return(text)
	}

	# No break in this output format (break_fun() returned NULL), so leave the text alone rather than splitting it
	slide_break_text <- break_fun()
	if (is.null(slide_break_text)) {
		return(text)
	}
	# Blank lines either side, so Pandoc reads `---` as a slide break rather than a heading underline
	break_token <- paste0("\n\n", slide_break_text, "\n\n")

	# The text already fits on the slides it has, so adding another break would only make a short slide
	existing_breaks <- gregexpr(break_token, text, fixed = TRUE)[[1]]
	if (any(existing_breaks != -1 & existing_breaks <= limit)) {
		return(text)
	}

	lines <- strsplit(text, "\n", fixed = TRUE)[[1]]
	line_start <- .line_starts(lines)

	# Breaking before a heading keeps each section together, so it's preferred to breaking mid-paragraph. The heading
	# is kept as it is, so it can still start the new slide.
	pos <- .heading_break_position(lines, line_start, limit, slide_levels)
	if (!is.na(pos)) {
		if (.has_break_after(text, pos, break_token)) {
			return(text)
		}
		return(paste0(substr(text, 1, pos), break_token, substr(text, pos + 1, nchar(text))))
	}

	code_lines <- .code_or_yaml_lines(lines)
	pos <- .text_break_position(text, limit, code_lines, line_start)
	if (is.na(pos)) {
		pos <- .position_outside_code(limit, lines, line_start, code_lines)
	}
	if (.has_break_after(text, pos, break_token)) {
		return(text)
	}

	# Drop the white space either side of the break, but keep the indentation of the line after it
	left <- sub("\\s+$", "", substr(text, 1, pos))
	right <- sub("^[ \t]*\n+|^[ \t]+", "", substr(text, pos + 1, nchar(text)))
	# A break with nothing on one side would add an empty slide and leave the text no shorter, so auto_slide_break()
	# would never finish
	if (!nzchar(left) || !nzchar(right)) {
		return(text)
	}

	paste0(left, break_token, right)
}

#' Is there already a slide break straight after `pos`? (internal)
#' @keywords internal
#' @noRd
.has_break_after <- function(text, pos, break_token) {
	substr(text, pos + 1, pos + nchar(break_token)) == break_token
}

#' Where to break before a heading, if there's one before the limit (internal)
#'
#' A heading at a slide level starts a new slide anyway, so breaking there costs nothing; any other heading is still
#' a better place than mid-paragraph. Within each kind, the last one before the limit fills the slide most.
#'
#' @return The position to cut after, or `NA`.
#' @keywords internal
#' @noRd
.heading_break_position <- function(lines, line_start, limit, slide_levels) {
	is_heading <- .is_heading_line(lines)
	levels <- nchar(sub("^(#+).*", "\\1", lines[is_heading]))
	starts <- line_start[is_heading]
	# A heading at the very start of the text can't be broken before: doing so would insert an empty segment and
	# leave the text unchanged, so auto_slide_break() would loop forever.
	usable <- starts > 1 & starts <= limit
	levels <- levels[usable]
	starts <- starts[usable]
	for (wanted in list(levels %in% slide_levels, !levels %in% slide_levels)) {
		if (any(wanted)) {
			return(max(starts[wanted]) - 1)
		}
	}
	NA_integer_
}

#' Where to break in running text: the last sentence end, paragraph break or space before the limit (internal)
#'
#' A sentence ends at `.`, `?` or `!` followed by white space, so "3.5", "e.g" and URLs aren't split. A break never
#' goes inside code, which would cut a chunk in two.
#'
#' @return The position to cut after, or `NA`.
#' @keywords internal
#' @noRd
.text_break_position <- function(text, limit, code_lines, line_start) {
	for (pattern in c("[.?!](?=\\s)", "\n\n", " ")) {
		found <- gregexpr(pattern, text, perl = TRUE)[[1]]
		found <- found[found != -1 & found <= limit]
		# Test the character after the cut: for a paragraph break that's the blank line, which is never code
		found <- found[!code_lines[findInterval(found + 1L, line_start)]]
		if (length(found)) {
			return(max(found))
		}
	}
	NA_integer_
}

#' Cut at the limit, unless that falls inside a code block (internal)
#'
#' With no sentence, paragraph or space to break at, the text is cut at the limit. Cutting a code block would break
#' the chunk, so the cut moves before the block, or after it if the text starts with it.
#'
#' @keywords internal
#' @noRd
.position_outside_code <- function(limit, lines, line_start, code_lines) {
	k <- findInterval(limit + 1L, line_start)
	if (!code_lines[k]) {
		return(limit)
	}
	first <- k
	while (first > 1L && code_lines[first - 1L]) {
		first <- first - 1L
	}
	if (first > 1L) {
		return(line_start[first] - 1L)
	}
	last <- k
	while (last < length(lines) && code_lines[last + 1L]) {
		last <- last + 1L
	}
	line_start[last] + nchar(lines[last])
}

#' Break text into slides that fit
#'
#' @description
#' Adds slide breaks to `text` until no stretch between breaks is longer than `limit` characters, using
#' [insert_slide_break()] to choose each break.
#'
#' @inheritParams insert_slide_break
#'
#' @return `text`, with slide breaks added. If `break_fun()` returns `NULL`, as [slide_break()] does outside
#'   PowerPoint, `text` is returned unchanged.
#' @examples
#' text <- paste(rep("A sentence of text.", 100), collapse = " ")
#' auto_slide_break(text, limit = 400, break_fun = function() "---")
#' @family PowerPoint
#' @export
auto_slide_break <- function(text, limit = 800, break_fun = slide_break, slide_levels = c(1, 2)) {
	slide_break_text <- break_fun()
	if (is.null(slide_break_text)) {
		return(text)
	}
	break_token <- paste0("\n\n", slide_break_text, "\n\n")

	# Every pass that changes the text adds at least one break before a later character, so there can never be more
	# passes than characters. Exceeding that means no progress is being made.
	max_passes <- nchar(text) + 1L

	for (pass in seq_len(max_passes)) {
		# insert_slide_break() adds one break per call, so each existing slide is split again until all fit
		segments <- strsplit(text, break_token, fixed = TRUE)[[1]]
		new_segments <- vapply(
			segments,
			insert_slide_break,
			character(1),
			limit = limit,
			break_fun = break_fun,
			slide_levels = slide_levels,
			USE.NAMES = FALSE
		)
		new_text <- paste(new_segments, collapse = break_token)
		if (identical(new_text, text)) {
			return(text)
		}
		text <- new_text
	}
	cli::cli_abort("{.fn auto_slide_break} could not make progress splitting the text.", class = "knittogether_error")
}

# Slide columns ----
#' Split a slide into two columns
#'
#' @description
#' Put `pptx_col_start()` before the first column's content, `pptx_col_break()` between the columns and
#' `pptx_col_end()` after the second column. Each returns the Markdown for that point, so use them in inline code.
#' They only do anything in PowerPoint output. In every other format, including Word and HTML, they return
#' nothing, and the content runs down the page as normal.
#'
#' @param width The column's width, as a percentage of the slide. In `pptx_col_start()` this is the first column; in
#'   `pptx_col_break()` the second. Defaults to 50.
#'
#' @return In PowerPoint output, the Markdown that starts, divides or ends the columns. Otherwise `NULL`.
#' @examples
#' # Outside a PowerPoint render these return NULL
#' pptx_col_start(width = 40)
#' pptx_col_break(width = 60)
#' pptx_col_end()
#' @family PowerPoint
#' @export
pptx_col_start <- function(width = 50) {
	if (is_pptx()) {
		paste0(":::: columns\n::: {.column width='", width, "%'}")
	}
}

#' @rdname pptx_col_start
#' @export
pptx_col_break <- function(width = 50) {
	if (is_pptx()) {
		paste0(":::\n::: {.column width='", width, "%'}")
	}
}

#' @rdname pptx_col_start
#' @export
pptx_col_end <- function() {
	if (is_pptx()) {
		paste0(":::\n::::")
	}
}

# Slide backgrounds ----

#' Compose/merge a background-image attribute (internal)
#'
#' @description
#' Internal utility used by header-processing functions. It takes the inner
#' contents of a header attribute block (e.g., `"foo='bar' size=large"`) and
#' either inserts or replaces a `background-image='...'` attribute.
#'
#' @param attr_inner Character string containing attributes without braces.
#' @param bg_path The background image path to insert.
#' @param overwrite Should existing `background-image` be replaced?
#'
#' @return A character string representing the merged attribute list, without
#'   braces.
#'
#' @keywords internal
#' @noRd
.compose_attr_with_bg <- function(attr_inner, bg_path, overwrite = TRUE) {
	bg_pattern <- "background-image\\s*=\\s*(['\"]).*?\\1"
	bg_attr <- paste0("background-image='", bg_path, "'")
	if (grepl(bg_pattern, attr_inner, perl = TRUE)) {
		return(if (overwrite) sub(bg_pattern, bg_attr, attr_inner, perl = TRUE) else attr_inner)
	}
	# Other attributes on the heading, such as an id that links point to, are kept
	trimws(paste(attr_inner, bg_attr))
}

#' The one background image in a folder whose name matches (internal)
#'
#' Matched by file name without the extension, so the user can name `"blue"` whether it's a `.png` or a `.jpg`. More
#' than one match is an error rather than a guess, because the wrong background on a slide is easy to miss.
#'
#' @param bg_dir The folder that holds the backgrounds.
#' @param keys Names to look for, any of which may match.
#' @return The path to the image.
#' @keywords internal
#' @noRd
.find_background <- function(bg_dir, keys) {
	files <- list.files(bg_dir, full.names = TRUE)
	hits <- files[tools::file_path_sans_ext(basename(files)) %in% keys]
	if (!length(hits)) {
		cli::cli_abort(
			"No matching background in {.file {bg_dir}}. Tried: {.val {keys}}.",
			class = "knittogether_error",
			call = rlang::caller_env()
		)
	}
	if (length(hits) > 1) {
		cli::cli_abort(
			"More than one background in {.file {bg_dir}} matches {.val {keys}}: {.file {basename(hits)}}. Exactly one must match.",
			class = "knittogether_error",
			call = rlang::caller_env()
		)
	}
	hits
}

#' Write a heading with a background image
#'
#' @description
#' In PowerPoint output, returns a heading with a background image, for section or title slides. In other formats it
#' returns a plain heading, or nothing if `include_html = FALSE`.
#'
#' The image is looked up in `bg_dir` by file name without its extension: the file named `bg` if you give it,
#' otherwise one named after the heading level (`level1.png` or `1.png`). Exactly one file must match. Make the
#' image the same size as your slides.
#'
#' @param level Heading level: 1 for `#`, 2 for `##` and so on. Defaults to 1.
#' @param title The heading text.
#' @param bg Optional. The image's file name without the extension, for example `"blue"` for `blue.png`.
#' @param include_html Logical. If `FALSE`, write nothing when the output isn't PowerPoint. Defaults to `TRUE`.
#' @param bg_dir The folder that holds the background images.
#'
#' @return The heading, ready to print in a chunk with `output: asis`, or `NULL`.
#' @examples
#' \dontrun{
#' pptx_section_slide(level = 1, title = "Results", bg = "blue", bg_dir = "backgrounds")
#' }
#' @family PowerPoint
#' @export
pptx_section_slide <- function(level = 1, title, bg = NULL, include_html = TRUE, bg_dir) {
	if (!is.numeric(level) || length(level) != 1L) {
		cli::cli_abort("{.arg level} must be a single number.", class = "knittogether_error")
	}

	if (!is.character(title) || length(title) != 1L) {
		cli::cli_abort("{.arg title} must be a single string.", class = "knittogether_error")
	}

	if (missing(bg_dir)) {
		cli::cli_abort("You must supply {.arg bg_dir}.", class = "knittogether_error")
	}

	hashes <- paste(rep("#", level), collapse = "")

	if (.pandoc_to("pptx")) {
		# A named background wins; otherwise look for one named after the level, so a folder of level1.png, level2.png
		# styles every section slide without naming each one
		keys <- if (!is.null(bg)) as.character(bg) else c(paste0("level", level), as.character(level))
		bg_path <- .find_background(bg_dir, keys)
		return(knitr::asis_output(paste0(hashes, " ", title, " {", .compose_attr_with_bg("", bg_path), "}")))
	}
	# Other formats have no slide backgrounds, but the heading is still part of the document
	if (include_html) {
		return(knitr::asis_output(paste(hashes, title)))
	}
	invisible(NULL)
}

#' Add a background image to headings in Markdown
#'
#' @description
#' Adds a background image to every heading of the given levels in `text`, for example all section slides in
#' converted Markdown. Headings inside code blocks are left alone.
#'
#' @param text A single string of Markdown.
#' @param levels The heading levels to change. Defaults to 1.
#' @param bg The image's file name without the extension, for example `"blue"` for `blue.png`.
#' @param bg_dir The folder that holds the background images.
#' @param overwrite Logical. If `TRUE` (the default), replace a background a heading already has.
#'
#' @return `text`, with the background added to those headings.
#' @examples
#' \dontrun{
#' add_pptx_backgrounds_to_headers(text, levels = 1, bg = "blue", bg_dir = "backgrounds")
#' }
#' @family PowerPoint
#' @export
add_pptx_backgrounds_to_headers <- function(text, levels = 1, bg, bg_dir, overwrite = TRUE) {
	if (!is.character(text) || length(text) != 1L) {
		cli::cli_abort("{.arg text} must be a single string.", class = "knittogether_error")
	}

	if (missing(bg_dir)) {
		cli::cli_abort("You must supply {.arg bg_dir}.", class = "knittogether_error")
	}

	if (!is.character(bg) || length(bg) != 1L) {
		cli::cli_abort("{.arg bg} must be a single string, for example {.val blue}.", class = "knittogether_error")
	}

	bg_path <- .find_background(bg_dir, bg)
	lines <- strsplit(text, "\n", fixed = TRUE)[[1]]
	# The heading's text, and its attribute block if it has one, so the background is added to the attributes it
	# already has rather than starting a second block, which Pandoc would read as part of the title
	heading_pattern <- "^\\s{0,3}(#{1,6})[ \\t]+(.+?)([ \\t]+\\{[^}]*\\})?\\s*$"
	# YAML and fenced code have `#` lines that aren't headings
	candidates <- which(!.code_or_yaml_lines(lines) & grepl(heading_pattern, lines, perl = TRUE))

	for (i in candidates) {
		parts <- regmatches(lines[i], regexec(heading_pattern, lines[i], perl = TRUE))[[1]]
		hashes <- parts[2]
		if (!nchar(hashes) %in% levels) {
			next
		}
		existing_attrs <- sub("^\\{(.*)\\}$", "\\1", trimws(parts[4]))
		attrs <- .compose_attr_with_bg(existing_attrs, bg_path, overwrite)
		lines[i] <- paste0(hashes, " ", trimws(parts[3]), " {", attrs, "}")
	}

	paste(lines, collapse = "\n")
}
