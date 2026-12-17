#' CSS that hides placeholder markers in HTML
#'
#' @description
#' Returns a CSS rule that hides markers written with the `PlaceholderMarker` style by [replace_placeholders()]
#' (`marker_mode = "hidden"`). Add it to an HTML document's styles. In Word, give the `PlaceholderMarker` character
#' style the Hidden font setting instead (see `vignette("office-styling")`).
#'
#' @param style The marker style or styles to hide. Defaults to `"PlaceholderMarker"`, the default
#'   `placeholder_style_hidden` in [replace_placeholders()]. If you set your own style name there, pass it here too.
#'
#' @return A CSS rule, as a string.
#' @examples
#' hide_markers_css()
#' hide_markers_css(c("PlaceholderMarker", "MyMarkerStyle"))
#' @family output format
#' @export
hide_markers_css <- function(style = "PlaceholderMarker") {
	if (!is.character(style) || !length(style) || any(!nzchar(style)) || any(grepl("[\"\\\\]", style))) {
		cli::cli_abort(
			"{.arg style} must be one or more style names, without quotes or backslashes.",
			class = "knittogether_error"
		)
	}
	selectors <- sprintf('span[data-custom-style="%s"]', style)
	paste0(paste(selectors, collapse = ", "), " { display: none !important; }")
}

#' @rdname is_html
#' @export
is_pptx <- function() {
	.pandoc_to("pptx")
}

#' @rdname is_html
#' @export
is_docx <- function() {
	.pandoc_to("docx")
}

#' @rdname is_html
#' @export
is_pdf <- function() {
	# PDF made with LaTeX, or with Typst in Quarto
	(.knitr_loaded() && knitr::is_latex_output()) || isTRUE(.pandoc_to("typst"))
}

#' Check the format being rendered
#'
#' @description
#' Use these in a Quarto or R Markdown document to do something only for one output format, for example to add
#' slide breaks only in PowerPoint. Outside a render, they all return `FALSE`. `is_pdf()` is `TRUE` for PDF made with
#' LaTeX or with Typst.
#'
#' @return `TRUE` if the document is being rendered to that format, otherwise `FALSE`.
#' @examples
#' if (is_pptx()) "Only in the slides"
#' @family output format
#' @export
is_html <- function() {
	.knitr_loaded() && knitr::is_html_output()
}

#' Name the format being rendered
#'
#' @return One of `"pptx"`, `"docx"`, `"pdf"`, `"html"` or `"unknown"`.
#' @examples
#' output_type()
#' @family output format
#' @export
output_type <- function() {
	if (is_pptx()) {
		"pptx"
	} else if (is_docx()) {
		"docx"
	} else if (is_pdf()) {
		"pdf"
	} else if (is_html()) {
		"html"
	} else {
		"unknown"
	}
}

#' Flag lines that are code or YAML front matter (internal)
#'
#' Marks lines inside fenced code blocks (```` ``` ```` or `~~~`, fence lines included) and inside YAML front
#' matter at the top of the document. Anything that looks for headings uses this, so that `#| echo: false` and
#' `# comments` in code are never taken for headings.
#'
#' @param lines Character vector, one element per line.
#' @return Logical vector the same length as `lines`.
#' @keywords internal
#' @noRd
.code_or_yaml_lines <- function(lines) {
	out <- logical(length(lines))
	front_matter_end <- .front_matter_end(lines)
	if (!is.na(front_matter_end)) {
		out[seq_len(front_matter_end)] <- TRUE
	}

	# The fence that opened the current code block, or NULL outside one. A block only closes with the same character
	# repeated at least as many times, so ```` can wrap an example that contains ```.
	fence <- NULL
	for (i in .seq2(if (is.na(front_matter_end)) 1L else front_matter_end + 1L, length(lines))) {
		if (is.null(fence)) {
			fence <- regmatches(lines[i], regexec("^ {0,3}(`{3,}|~{3,})", lines[i]))[[1]][2]
			fence <- if (is.na(fence)) NULL else fence
			out[i] <- !is.null(fence)
			next
		}
		out[i] <- TRUE
		closing_fence_pattern <- paste0("^ {0,3}", substr(fence, 1, 1), "{", nchar(fence), ",}\\s*$")
		if (grepl(closing_fence_pattern, lines[i])) {
			fence <- NULL
		}
	}
	out
}

#' The line that closes YAML front matter (internal)
#'
#' Front matter only counts at the very top of a file: a `---` further down is a horizontal rule or a slide break.
#' Pandoc accepts `...` as well as `---` to close it.
#'
#' @param lines Character vector, one element per line.
#' @return The line number of the closing fence, or `NA` if the file has no front matter.
#' @keywords internal
#' @noRd
.front_matter_end <- function(lines) {
	if (!length(lines) || !grepl("^---\\s*$", lines[1])) {
		return(NA_integer_)
	}
	end <- which(grepl("^(---|\\.\\.\\.)\\s*$", lines))
	end[end > 1L][1]
}

#' Character position where each line starts, in the lines joined by `\n` (internal)
#'
#' Markers and placeholders are found by searching the whole text, because a draft block can span lines. Pair this
#' with `findInterval(pos, starts)` to turn a match position back into the line number people see in their editor.
#'
#' @keywords internal
#' @noRd
.line_starts <- function(lines) {
	cumsum(c(1L, nchar(lines[-length(lines)]) + 1L))
}

#' Make text safe to search for with a regular expression (internal)
#'
#' Prefixes and draft markers are the user's own text, so a prefix such as `"ph."` must match a dot, not any
#' character.
#'
#' @keywords internal
#' @noRd
.regex_escape <- function(x) {
	gsub("([.|()\\^{}+$*?\\[\\]\\\\])", "\\\\\\1", x)
}

#' Regular expression for any placeholder with a given prefix (internal)
#'
#' IDs are limited to letters, digits and `_` by [define_content()], so this is everything a placeholder can be.
#'
#' @keywords internal
#' @noRd
.token_pattern <- function(prefix) {
	paste0(.regex_escape(prefix), "[A-Za-z0-9_]+")
}

#' Regular expression that finds one placeholder, as a whole word (internal)
#'
#' Matches `token` exactly, but not as part of a longer name, so `placeholder_plot` isn't found inside
#' `placeholder_plot_2` or `my_placeholder_plot`.
#'
#' @keywords internal
#' @noRd
.token_regex <- function(token) {
	paste0("(?<![A-Za-z0-9_])", .regex_escape(token), "(?![A-Za-z0-9_])")
}

#' Replace each match of a pattern with what a function returns for it (internal)
#'
#' `gsub()` can only put back captured groups, but rewriting a link needs to look at what it points to first.
#' `regmatches<-` inserts the results literally, so backslashes in them need no escaping.
#'
#' @param x Character vector.
#' @param pattern A Perl regular expression.
#' @param replace A function taking one matched string and returning its replacement.
#' @keywords internal
#' @noRd
.replace_matches <- function(x, pattern, replace) {
	matches <- gregexpr(pattern, x, perl = TRUE)
	regmatches(x, matches) <- lapply(regmatches(x, matches), function(found) {
		vapply(found, replace, character(1), USE.NAMES = FALSE)
	})
	x
}

#' Which lines are Markdown headings (`#`, `##` and so on), outside code and YAML (internal)
#'
#' @param lines Character vector, one element per line.
#' @return Logical vector the same length as `lines`.
#' @keywords internal
#' @noRd
.is_heading_line <- function(lines) {
	grepl("^#{1,6}([ \t]|$)", lines) & !.code_or_yaml_lines(lines)
}

#' Split text into lines, keeping trailing empty lines (internal)
#'
#' The inverse of `paste(lines, collapse = "\n")`. `strsplit()` drops one trailing empty line, which would remove a
#' blank line from the end of a file each time it is read and written.
#'
#' @param txt A single string.
#' @return Character vector, one element per line.
#' @keywords internal
#' @noRd
.split_lines <- function(txt) {
	out <- strsplit(txt, "\n", fixed = TRUE)[[1]]
	if (endsWith(txt, "\n")) c(out, "") else out
}

#' Whether knitr is loaded (internal)
#'
#' knitr is only suggested. It is always loaded during a render, and outside one the format checks return `FALSE`.
#' @keywords internal
#' @noRd
.knitr_loaded <- function() isNamespaceLoaded("knitr")

#' knitr::pandoc_to(), wrapped so tests can pretend to render to a given format (internal)
#' @keywords internal
#' @noRd
.pandoc_to <- function(fmt) .knitr_loaded() && knitr::pandoc_to(fmt)

#' Mark text to be written into the document as it is, like knitr::asis_output() (internal)
#'
#' Builds knitr's `knit_asis` object directly, so it works without knitr installed.
#' @keywords internal
#' @noRd
.asis_output <- function(x) structure(x, class = "knit_asis")

#' Use `y` when `x` is NULL (internal)
#'
#' Base R has `%||%` only from R 4.4.0, and the package supports R 4.1.0.
#' @keywords internal
#' @noRd
`%||%` <- function(x, y) if (is.null(x)) y else x
