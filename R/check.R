#' Find broken draft blocks before clearing them
#'
#' @description
#' Checks a Markdown file for draft blocks that [clean_markdown()] can't turn back into placeholders. This happens
#' when a writer deletes or moves a draft line, or the hidden placeholder marker, in Word. Run it on the converted
#' Markdown before `clean_markdown(clear_draft = TRUE)`, and fix any problems it finds in the Word document or the
#' Markdown.
#'
#' It reports four kinds of problem:
#'
#' * `"start-without-end"`: a `draft_mode_prefix` line with no `draft_mode_suffix` after it. `clean_markdown()`
#'   stops clearing at this block and leaves the rest of the file unchanged.
#' * `"end-without-start"`: a `draft_mode_suffix` with no `draft_mode_prefix` before it. It is left in the text.
#' * `"nested-start"`: a second `draft_mode_prefix` before the first block has ended. The two blocks are treated as
#'   one, and only the first placeholder is kept.
#' * `"no-placeholder"`: a complete block with no placeholder in it, usually because the marker was deleted. The
#'   block is removed with nothing to fill it again.
#'
#' @inheritParams clean_markdown
#' @param markdown_file
#'    Path to the Markdown file to check.
#'
#' @return A data frame with one row per problem and columns `line` (where the problem starts), `issue` and
#'   `snippet`. It has no rows if nothing is wrong.
#' @examples
#' md <- tempfile(fileext = ".md")
#' writeLines(c(
#'   "Total: DRAFT_CONTENT_START",
#'   "[placeholder_total]{custom-style=\"PlaceholderMarker\"}",
#'   "`r nrow(mtcars)`",
#'   "DRAFT_CONTENT_END",
#'   "",
#'   "DRAFT_CONTENT_START",
#'   "A block whose marker was deleted",
#'   "DRAFT_CONTENT_END"
#' ), md)
#' check_markers(md)
#' @family checking
#' @export
check_markers <- function(
	markdown_file,
	placeholder_prefix = "placeholder_",
	draft_mode_prefix = "DRAFT_CONTENT_START",
	draft_mode_suffix = "DRAFT_CONTENT_END"
) {
	if (!file.exists(markdown_file)) {
		cli::cli_abort("File not found: {.file {markdown_file}}", class = "knittogether_error")
	}
	lines <- readLines(markdown_file, warn = FALSE)

	# Every start and end marker, in the order they appear
	find <- function(marker, type) {
		hits <- gregexpr(marker, lines, fixed = TRUE)
		do.call(
			rbind,
			lapply(seq_along(hits), function(i) {
				pos <- hits[[i]]
				if (pos[1] == -1) {
					return(NULL)
				}
				data.frame(line = i, col = as.integer(pos), type = type, stringsAsFactors = FALSE)
			})
		)
	}
	events <- rbind(
		data.frame(line = integer(), col = integer(), type = character(), stringsAsFactors = FALSE),
		find(draft_mode_prefix, "start"),
		find(draft_mode_suffix, "end")
	)
	events <- events[order(events$line, events$col), , drop = FALSE]

	problems <- list()
	add <- function(line, issue) {
		problems[[length(problems) + 1L]] <<- data.frame(
			line = line,
			issue = issue,
			snippet = substr(lines[line], 1, 120),
			stringsAsFactors = FALSE
		)
	}

	token_re <- paste0(.regex_escape(placeholder_prefix), "[A-Za-z0-9_]+")
	open <- NULL
	for (k in seq_len(nrow(events))) {
		ev <- events[k, ]
		if (ev$type == "start") {
			if (!is.null(open)) {
				add(ev$line, "nested-start")
			} else {
				open <- ev
			}
		} else if (is.null(open)) {
			add(ev$line, "end-without-start")
		} else {
			# The text between this block's markers, which may span lines
			inner <- paste(lines[open$line:ev$line], collapse = "\n")
			if (!grepl(token_re, inner, perl = TRUE)) {
				add(open$line, "no-placeholder")
			}
			open <- NULL
		}
	}
	if (!is.null(open)) {
		add(open$line, "start-without-end")
	}

	out <- do.call(
		rbind,
		c(
			list(data.frame(line = integer(), issue = character(), snippet = character(), stringsAsFactors = FALSE)),
			problems
		)
	)
	out <- out[order(out$line), , drop = FALSE]
	rownames(out) <- NULL

	if (nrow(out) == 0) {
		cli::cli_inform(c("v" = "No problems found with the draft blocks in {.file {markdown_file}}."))
	} else {
		cli::cli_inform(c("!" = "Found {nrow(out)} problem{?s} with the draft blocks in {.file {markdown_file}}."))
	}
	out
}

#' Show what the writer changed between two drafts
#'
#' @description
#' Compares two versions of a document's Markdown and shows the differences side by side, so you can see what the
#' writer changed in Word before you refresh the R output. By default draft blocks are reduced to their placeholders
#' in both files first, so the R output itself doesn't show up as a change.
#'
#' A typical use is to compare the filled Markdown you sent to Word with the converted Markdown of the version that
#' came back.
#'
#' Pandoc wraps long lines, so an edit near the start of a paragraph can shift every line after it. Convert with
#' `convert_markdown(pandoc_args = "--wrap=none")` to keep each paragraph on one line and get a cleaner diff.
#'
#' The idea comes from `redoc_diff()` in the [redoc](https://github.com/tribalxg/redoc) package by Noam Ross.
#'
#' @inheritParams clean_markdown
#' @param old,new
#'    Paths to the earlier and later Markdown files.
#' @param ignore_draft
#'    Logical. If `TRUE` (the default), replace each draft block with its placeholder in both files before comparing.
#' @param ...
#'    Passed to [diffobj::diffChr()], for example `mode = "unified"` or `format = "html"`.
#'
#' @return A `Diff` object from the diffobj package. It shows the differences when printed, in the console or the
#'   Viewer pane.
#' @examples
#' \dontrun{
#' diff_drafts("draft_sent.md", "draft_returned.md")
#' }
#' @family checking
#' @export
diff_drafts <- function(
	old,
	new,
	ignore_draft = TRUE,
	placeholder_prefix = "placeholder_",
	draft_mode_prefix = "DRAFT_CONTENT_START",
	draft_mode_suffix = "DRAFT_CONTENT_END",
	...
) {
	rlang::check_installed("diffobj", reason = "to compare drafts.")

	read <- function(path) {
		if (!file.exists(path)) {
			cli::cli_abort("File not found: {.file {path}}", class = "knittogether_error")
		}
		lines <- readLines(path, warn = FALSE)
		if (isTRUE(ignore_draft)) {
			lines <- .clear_draft_stream(lines, draft_mode_prefix, draft_mode_suffix, placeholder_prefix)
		}
		lines
	}

	diffobj::diffChr(read(old), read(new), tar.banner = basename(old), cur.banner = basename(new), ...)
}
