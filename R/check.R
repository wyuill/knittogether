#' Find broken draft blocks before clearing them
#'
#' @description
#' Checks a Markdown file for draft blocks that [clean_markdown()] can't turn back into placeholders. This happens
#' when a writer deletes, moves or retypes a draft fence, such as `placeholder_end_plot`, in Word. Run it on the
#' converted Markdown before `clean_markdown(clear_draft = TRUE)`, and fix any problems it finds in the Word document
#' or the Markdown.
#'
#' It reports these problems:
#'
#' * `"start-without-end"`: a start fence, such as `placeholder_start_plot`, with no end fence after it.
#'   `clean_markdown()` can't clear this block, or anything after it.
#' * `"end-without-start"`: an end fence with no start fence before it. It is left in the text.
#' * `"nested-start"`: a second start fence before the first block has ended. `clean_markdown()` can't clear the block.
#' * `"mismatched-end"`: a block that ends with the end fence for another placeholder, such as
#'   `placeholder_start_plot ... placeholder_end_table`. It can't be cleared.
#' * `"old-format"`: a draft block from knittogether 0.1, `DRAFT_CONTENT_START ... DRAFT_CONTENT_END`, that can't be
#'   converted to fences because it has no placeholder in it, or a `DRAFT_CONTENT_END` with no start. Old blocks
#'   that do have a placeholder are converted without a problem.
#' * `"chunk-not-alone"`, only if you give `code_content`: a placeholder filled with a code chunk that shares its
#'   line with other text, for example inside a sentence, heading or table cell. knitr only runs a chunk that starts
#'   on a line of its own, so the chunk wouldn't run.
#'
#' @inheritParams clean_markdown
#' @param markdown_file
#'    Path to the Markdown file to check.
#' @param code_content
#'    Optional. The content for each placeholder, as made by [placeholder_map()]. If given, placeholders filled with
#'    a chunk are checked to be on a line of their own. Run this check on a file whose draft blocks have been
#'    cleared, or on the writer's first draft.
#'
#' @return A data frame with one row per problem and columns `line`, `issue` and
#'   `snippet`. A problem with a draft block is reported on the line where the block starts, even when the stray
#'   fence is further down, since that's the block the writer needs to look at. A block can have more than one
#'   problem. It has no rows if nothing is wrong.
#' @examples
#' md <- tempfile(fileext = ".md")
#' writeLines(c(
#'   "Total: placeholder_start_total 32 placeholder_end_total",
#'   "",
#'   "placeholder_start_plot",
#'   "A block whose end fence was deleted"
#' ), md)
#' check_drafts(md)
#' @family checking
#' @export
check_drafts <- function(
	markdown_file,
	placeholder_prefix = "placeholder_",
	code_content = NULL
) {
	.check_file(markdown_file)
	lines <- readLines(markdown_file, warn = FALSE)

	# Blocks are paired by .parse_stage(), the same reader clean_markdown() and the validation report use, so all three
	# agree on what counts as broken. A block can have more than one problem, and each is its own row.
	blocks <- .broken_blocks(lines, placeholder_prefix)
	block_issues <- strsplit(blocks$problem, "; ", fixed = TRUE)
	old <- .old_format_lines(lines, placeholder_prefix)
	issues <- data.frame(
		line = as.integer(c(rep(blocks$line, lengths(block_issues)), old$line)),
		issue = c(as.character(unlist(block_issues)), rep("old-format", nrow(old))),
		stringsAsFactors = FALSE
	)

	# Chunk placeholders that share their line with other text. Only checked when code_content says which placeholders
	# are chunks: an inline placeholder in a sentence is fine.
	chunk_ids <- names(Filter(function(s) inherits(s, "content_spec") && identical(s$output_mode, "chunk"), code_content))
	# Styling such as **placeholder_plot** is removed before filling, so it doesn't stop a placeholder being alone on
	# its line. Removing it keeps every line where it was, so the line numbers still match the file.
	unstyled <- .strip_placeholder_styling(lines, placeholder_prefix)
	for (id in chunk_ids) {
		misplaced <- .chunk_placement_problems(unstyled, paste0(placeholder_prefix, id))
		issues <- rbind(issues, data.frame(line = misplaced$line, issue = rep("chunk-not-alone", nrow(misplaced))))
	}

	out <- issues[order(issues$line), , drop = FALSE]
	out$snippet <- substr(lines[out$line], 1, 120)
	rownames(out) <- NULL

	if (nrow(out) == 0) {
		cli::cli_inform(c("v" = "No problems found in {.file {markdown_file}}."))
	} else {
		cli::cli_inform(c("!" = "Found {nrow(out)} problem{?s} in {.file {markdown_file}}."))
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
#' A draft block that is broken, for example missing its end fence, can't be reduced, so you'll get a warning naming
#' its line, as [check_drafts()] would.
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
	...
) {
	rlang::check_installed("diffobj", reason = "to compare drafts.")

	read <- function(path) {
		.check_file(path)
		lines <- readLines(path, warn = FALSE)
		if (!isTRUE(ignore_draft)) {
			return(lines)
		}
		# A broken block can't be reduced to its placeholder, so its R output may show as a change. Say which blocks,
		# in the same words as clean_markdown().
		problems <- .draft_problems(lines, placeholder_prefix)
		if (length(problems)) {
			intro <- "Found {length(problems)} broken draft block{?s} in {.file {path}}, so {?its/their} R output may show as changes:"
			cli::cli_warn(c(intro, problems))
		}
		.clear_draft_stream(lines, placeholder_prefix)
	}

	diffobj::diffChr(read(old), read(new), tar.banner = basename(old), cur.banner = basename(new), ...)
}

#' Find chunk placeholders that share their line with other text (internal)
#'
#' knitr only runs a chunk whose fence starts a line, so a chunk placeholder must be on a line of its own. Used by
#' [replace_placeholders()] to warn and by [check_drafts()] to report.
#'
#' @param lines Character vector of lines.
#' @param placeholder The full placeholder, such as `"placeholder_plot"`.
#' @return A data frame with `line`, `where` (`"heading"`, `"table"` or `"text"`) and `snippet`, one row per line
#'   where the placeholder isn't alone.
#' @keywords internal
#' @noRd
.chunk_placement_problems <- function(lines, placeholder) {
	placeholder_pattern <- .placeholder_pattern(placeholder, exact = TRUE)
	hits <- which(grepl(placeholder_pattern, lines, perl = TRUE) & !.code_or_yaml_lines(lines))
	alone <- trimws(lines[hits]) == placeholder
	hits <- hits[!alone]

	where <- ifelse(.is_heading_line(lines)[hits], "heading", ifelse(grepl("^\\s*[|+]", lines[hits]), "table", "text"))
	data.frame(line = hits, where = where, snippet = substr(lines[hits], 1, 120), stringsAsFactors = FALSE)
}
