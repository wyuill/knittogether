#' Check images and tables have alt text or captions
#'
#' @description
#' Scans Markdown or HTML for images and tables a screen reader user couldn't make sense of:
#'
#' * An image inside a figure needs a descriptive caption. Its alt text isn't checked, because the caption is what
#'   gets read out.
#' * An image outside a figure needs descriptive alt text. In Markdown this is the text in `![...]` or a
#'   `fig-alt` attribute.
#' * A table needs a descriptive caption: a Markdown `Table:` or `:` caption line before or after it, an HTML
#'   `<caption>` or an `aria-label`.
#' * `reactable` and `ggiraph` widgets need a descriptive caption or label. In rendered HTML that's a `<figure>`
#'   with a `<figcaption>`, a `<caption>` or an `aria-label`. In Markdown or Quarto source, where the widget is
#'   still code, a chunk that calls `reactable()` or `girafe()` needs a `fig-cap`, `fig-alt` or `tbl-cap` option.
#'
#' Missing text, and text that says nothing about the content such as "Figure 1" or "Img 4", are both reported.
#'
#' Images and HTML are checked everywhere, including inside code chunks, because code often writes them, for example
#' an `<img>` tag in a raw HTML block. Markdown tables and caption lines inside code chunks are ignored, since they
#' aren't rendered as tables.
#'
#' @param lines The text to check, Markdown or rendered HTML: a character vector with one line per element, a single
#'   string with line breaks, or an `htmltools::HTML()` object.
#' @param output Optional. A path to save the results to as a CSV file. Defaults to `NULL`.
#' @return A data frame with one row per problem and columns `kind`, `line`, `src`, `issue` and `snippet`.
#' @examples
#' accessibility_scan(c("![](plot.png)", "", "![A line chart of rising costs](costs.png)"))
#' @family checking
#' @export
accessibility_scan <- function(lines, output = NULL) {
	lines <- as.character(lines)
	# One string with line breaks (an htmltools::HTML() object, or a file read whole) is split, so the line numbers
	# reported point somewhere useful
	if (length(lines) == 1L && grepl("\n", lines, fixed = TRUE)) {
		lines <- strsplit(lines, "\n", fixed = TRUE)[[1]]
	}
	# HTML elements and Markdown images can span lines, so they're searched for in the whole text and their position
	# turned back into a line number
	text <- paste(lines, collapse = "\n")
	line_starts <- .line_starts(lines)
	line_at <- function(pos) findInterval(pos, line_starts)
	figures <- .figures(text)

	found <- rbind(
		.scan_md_images(text, line_at),
		.scan_html_images(text, line_at, figures),
		.scan_md_tables(lines),
		.scan_html_tables(text, line_at),
		.scan_widgets(text, line_at, figures),
		# Before rendering, a widget is still code, so the chunk's caption options are checked instead
		.scan_widget_chunks(lines)
	)
	found <- found[order(found$line, found$kind), , drop = FALSE]
	rownames(found) <- NULL

	if (!is.null(output)) {
		utils::write.csv(found, output, row.names = FALSE)
	}
	found
}

# Helpers: shared ----

#' Is text missing, or a label that says nothing about the content? (internal)
#'
#' "Figure 1", "Fig. 2", "Table 3:" or "Img 4" tell a screen reader user that there's a picture or table, but not
#' what it shows, so they count as missing.
#'
#' @keywords internal
#' @noRd
.is_generic_text <- function(txt) {
	txt <- as.character(txt)
	txt[is.na(txt)] <- ""
	# stri_trim_both() also trims non-breaking spaces, which Word puts in captions
	txt <- stringi::stri_replace_all_regex(stringi::stri_trim_both(txt), "\\s+", " ")
	generic <- stringi::stri_detect_regex(txt, "^(?i)(figure|fig|table|tbl|image|img|plot)\\.?\\s*\\d+\\s*[:\\.]?$")
	!nzchar(txt) | (generic %in% TRUE)
}

#' Rows of the results table (internal)
#'
#' Every check reports the same columns, so they can be combined with `rbind()`. Zero-length arguments give zero rows.
#'
#' @keywords internal
#' @noRd
.problem_rows <- function(kind, line, issue, snippet, src = "") {
	n <- length(line)
	data.frame(
		kind = rep_len(as.character(kind), n),
		line = as.integer(line),
		src = rep_len(as.character(src), n),
		issue = rep_len(as.character(issue), n),
		snippet = substr(snippet, 1, 180),
		stringsAsFactors = FALSE
	)
}

#' Start and end of each match of a pattern in the text (internal)
#'
#' `(?s)` is on, so `.` matches a line break: HTML elements are often written over several lines.
#'
#' @return A two-column matrix, with no rows if nothing matches.
#' @keywords internal
#' @noRd
.locate <- function(text, pattern) {
	stringi::stri_locate_all_regex(text, pattern, omit_no_match = TRUE, dotall = TRUE)[[1]]
}

#' The value of an HTML or Pandoc attribute, such as `alt="..."`, or `""` (internal)
#' @keywords internal
#' @noRd
.attr_value <- function(x, name) {
	value <- stringi::stri_match_first_regex(x, paste0(name, "\\s*=\\s*(['\"])(.*?)\\1"))[, 3]
	ifelse(is.na(value), "", value)
}

#' The text inside the first `<tag>...</tag>`, or `""` (internal)
#' @keywords internal
#' @noRd
.tag_text <- function(x, tag) {
	value <- stringi::stri_match_first_regex(x, paste0("<", tag, "[^>]*>(.*?)</", tag, ">"), dotall = TRUE)[, 2]
	ifelse(is.na(value), "", value)
}

#' Every `<figure>` in the text, and whether it has a descriptive caption (internal)
#'
#' Inside a figure the `<figcaption>` is what a screen reader announces, so it takes the place of an image's alt text
#' or a widget's label.
#'
#' @return A data frame with `start`, `stop` (character positions) and `captioned`.
#' @keywords internal
#' @noRd
.figures <- function(text) {
	locs <- .locate(text, "<figure[^>]*>.*?</figure>")
	blocks <- stringi::stri_sub(text, locs[, 1], locs[, 2])
	data.frame(start = locs[, 1], stop = locs[, 2], captioned = !.is_generic_text(.tag_text(blocks, "figcaption")))
}

#' Which positions fall inside one of the figures (internal)
#' @keywords internal
#' @noRd
.in_figure <- function(pos, figures) {
	vapply(pos, function(p) any(figures$start <= p & figures$stop >= p), logical(1))
}

# Helpers: one check each ----

#' Markdown images without descriptive alt text (internal)
#' @keywords internal
#' @noRd
.scan_md_images <- function(text, line_at) {
	pattern <- "!\\[([^\\]]*)]\\(([^)]+)\\)(?:\\{[^}]*\\})?"
	locs <- .locate(text, pattern)
	images <- stringi::stri_sub(text, locs[, 1], locs[, 2])
	parts <- stringi::stri_match_first_regex(images, pattern)
	# Quarto's fig-alt attribute, as in ![](plot.png){fig-alt="..."}, gives alt text separately from the caption, so
	# either one is enough
	attrs <- stringi::stri_match_first_regex(images, "\\{([^}]*)\\}$")[, 2]
	bad <- .is_generic_text(parts[, 2]) & .is_generic_text(.attr_value(attrs, "fig-alt"))
	.problem_rows("image-md", line_at(locs[bad, 1]), "missing-or-generic-alt", images[bad], src = parts[bad, 3])
}

#' HTML images without descriptive alt text, or in a figure without a descriptive caption (internal)
#' @keywords internal
#' @noRd
.scan_html_images <- function(text, line_at, figures) {
	locs <- .locate(text, "<img\\b[^>]*?>")
	tags <- stringi::stri_sub(text, locs[, 1], locs[, 2])
	in_figure <- .in_figure(locs[, 1], figures)
	in_captioned <- .in_figure(locs[, 1], figures[figures$captioned, , drop = FALSE])
	fail_caption <- in_figure & !in_captioned
	fail_alt <- !in_figure & .is_generic_text(.attr_value(tags, "alt"))
	bad <- fail_caption | fail_alt
	issue <- ifelse(fail_caption[bad], "missing-or-generic-caption", "missing-or-generic-alt")
	.problem_rows("image-html", line_at(locs[bad, 1]), issue, tags[bad])
}

#' Markdown tables without a descriptive caption (internal)
#'
#' Pandoc reads a caption from a paragraph starting `Table:` or `:` just before or just after the table. Tables in
#' code chunks are skipped, as they're shown as code, not as tables.
#'
#' @keywords internal
#' @noRd
.scan_md_tables <- function(lines) {
	n <- length(lines)
	in_code <- .code_or_yaml_lines(lines)
	# Pipe table rows start with |. Grid tables also have border lines such as +-----+=====+, but a line starting
	# with "+ " is a list item, not a table.
	is_table <- !in_code & (grepl("^\\s*\\|", lines) | grepl("^\\s*\\+[-=:+]+\\s*$", lines))

	# Each run of table lines, and the non-blank lines either side of it (0 or n + 1 if there's none)
	runs <- rle(is_table)
	ends <- cumsum(runs$lengths)
	starts <- ends - runs$lengths + 1L
	starts <- starts[runs$values]
	ends <- ends[runs$values]
	idx <- seq_len(n)
	nonblank <- grepl("\\S", lines)
	prev_nonblank <- c(0L, cummax(ifelse(nonblank, idx, 0L)))[starts]
	next_nonblank <- c(rev(cummin(rev(ifelse(nonblank, idx, n + 1L)))), n + 1L)[ends + 1L]

	# A table separated from the one before it only by blank lines is counted as part of it, so the pair is reported
	# once rather than twice
	first_of_block <- !c(FALSE, is_table)[prev_nonblank + 1L]
	caption_lines <- grepl("^\\s*(Table)?:\\s", lines) & !in_code
	captions <- c("", ifelse(caption_lines, sub("^\\s*(Table)?:\\s*", "", lines), ""), "")
	caption <- ifelse(nzchar(captions[prev_nonblank + 1L]), captions[prev_nonblank + 1L], captions[next_nonblank + 1L])

	bad <- first_of_block & .is_generic_text(caption)
	.problem_rows("table-md", starts[bad], "missing-or-generic-caption", lines[starts[bad]])
}

#' HTML tables without a descriptive caption or label (internal)
#' @keywords internal
#' @noRd
.scan_html_tables <- function(text, line_at) {
	locs <- .locate(text, "<table[^>]*>.*?</table>")
	tables <- stringi::stri_sub(text, locs[, 1], locs[, 2])
	labelled <- !.is_generic_text(.tag_text(tables, "caption")) | !.is_generic_text(.attr_value(tables, "aria-label"))
	.problem_rows("table-html", line_at(locs[!labelled, 1]), "missing-or-generic-caption", tables[!labelled])
}

#' reactable and ggiraph widgets in rendered HTML without a caption or label (internal)
#' @keywords internal
#' @noRd
.scan_widgets <- function(text, line_at, figures) {
	captioned_figures <- figures[figures$captioned, , drop = FALSE]
	rows <- lapply(c("reactable", "girafe"), function(widget) {
		# htmlwidgets give their container the widget's name as a class: "reactable html-widget", "girafe html-widget"
		locs <- .locate(text, paste0("<div[^>]*class=[\"'][^\"']*\\b", widget, "\\b[^\"']*[\"'][^>]*>"))
		tags <- stringi::stri_sub(text, locs[, 1], locs[, 2])
		# A caption would be inside the widget's container, so look as far as the next closing div. The 2000 character
		# cap keeps this quick on large widgets, whose data is inlined as JSON.
		inside <- stringi::stri_sub(text, locs[, 1], pmin(nchar(text), locs[, 2] + 2000L))
		inside <- sub("(?s)</div>.*$", "", inside, perl = TRUE)
		labelled <- !.is_generic_text(.attr_value(tags, "aria-label")) |
			!.is_generic_text(.tag_text(inside, "caption")) |
			.in_figure(locs[, 1], captioned_figures)
		kind <- if (widget == "girafe") "ggiraph" else widget
		.problem_rows(kind, line_at(locs[!labelled, 1]), "missing-or-generic-caption", tags[!labelled])
	})
	do.call(rbind, rows)
}

#' Widget chunks without a caption option (internal)
#'
#' Looks for code chunks that call `reactable()` or `girafe()` and checks they set a descriptive `fig-cap`,
#' `fig-alt` or `tbl-cap`, either as `#|` options or in the chunk header (`fig.cap=`, `fig.alt=`, `tbl.cap=`).
#'
#' @param lines Character vector of lines.
#' @keywords internal
#' @noRd
.scan_widget_chunks <- function(lines) {
	in_code <- .code_or_yaml_lines(lines)
	is_header <- in_code & grepl("^ {0,3}(`{3,}|~{3,})\\s*\\{", lines)
	rows <- lapply(which(is_header), function(start) {
		# The chunk runs until the run of code lines ends, or the next chunk starts
		end <- start
		while (end < length(lines) && in_code[end + 1L] && !is_header[end + 1L]) {
			end <- end + 1L
		}
		.widget_chunk_problem(lines[start], lines[.seq2(start + 1L, end)], start)
	})
	do.call(rbind, c(list(.problem_rows(character(), integer(), character(), character())), rows))
}

#' A problem row for one chunk, if it makes a widget with no caption option (internal)
#' @keywords internal
#' @noRd
.widget_chunk_problem <- function(header, body, line) {
	calls <- regmatches(paste(body, collapse = "\n"), gregexpr("\\b(reactable|girafe)\\s*\\(", paste(body, collapse = "\n")))[[1]]
	if (!length(calls)) {
		return(NULL)
	}
	yaml_options <- regmatches(body, regexpr("^#\\|\\s*(fig-cap|fig-alt|tbl-cap)\\s*:.*$", body))
	yaml_values <- trimws(gsub("^['\"]|['\"]$", "", trimws(sub("^#\\|\\s*[a-z-]+\\s*:", "", yaml_options))))
	header_pattern <- "(fig[-.]cap|fig[-.]alt|tbl[-.]cap)\\s*[:=]\\s*(['\"]?)(.*?)\\2\\s*(,|\\}|$)"
	header_options <- regmatches(header, gregexpr(header_pattern, header, perl = TRUE))[[1]]
	header_values <- sub(header_pattern, "\\3", header_options, perl = TRUE)
	if (any(!.is_generic_text(c(yaml_values, header_values)))) {
		return(NULL)
	}
	widget <- sub("\\s*\\($", "", calls[1])
	kind <- paste0(if (widget == "girafe") "ggiraph" else widget, "-chunk")
	.problem_rows(kind, line, "missing-or-generic-caption", header)
}
