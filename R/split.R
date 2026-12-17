#' Split a long Markdown file into one file per section
#'
#' @description
#' Cuts a Markdown file at each line that matches `split_pattern`, by default each level 1 heading, and writes each
#' section to its own folder. Use it to turn a long report into pages for a Quarto website, where each folder
#' becomes one page in the side navigation.
#'
#' Lines inside code chunks and YAML front matter are never split points, so a `# comment` in an R chunk is safe.
#'
#' With `qmd = "separate"` or `"embed"`, each section's heading becomes the page `title` in its YAML, with an
#' `order` so the pages stay in sequence, and is removed from the body.
#'
#' Moving a section into a folder breaks relative `{{< include >}}` paths. By default they are rewritten to point
#' back to the same files from the new folder. Turn this off with `rewrite_includes = FALSE` if your includes
#' already use paths from the project root.
#'
#' @param markdown_file
#'   Path to the Markdown file to split.
#' @param output_dir
#'   Where to write the sections. `NULL` (the default) makes a folder for each section in the working directory,
#'   named after its heading. A single folder puts those section folders inside it. Otherwise, give one folder per
#'   section.
#' @param split_pattern
#'   A regular expression matching the lines to split at. Defaults to `"^# "`, level 1 headings.
#' @param qmd
#'   What to write for each section:
#'   * `"none"` (the default) writes `output.md` and keeps the heading.
#'   * `"separate"` writes `output.md` and an `index.qmd` that includes it.
#'   * `"embed"` writes only an `index.qmd`, with the section's Markdown in it.
#' @param rewrite_includes
#'   Logical. If `TRUE` (the default), rewrite relative include paths so they still work from each section's folder.
#'   Applies when `qmd` is `"separate"` or `"embed"`.
#'
#' @return A character vector of paths to the created files. If there was content before the first split point (for
#'   example YAML front matter), it is saved to `split_preamble.md` beside the input file and its path comes first.
#'
#' @examples
#' \dontrun{
#' split_markdown("report.md", output_dir = "pages", qmd = "separate")
#' }
#' @family long documents
#' @export
split_markdown <- function(
	markdown_file,
	output_dir = NULL,
	split_pattern = "^# ",
	qmd = c("none", "separate", "embed"),
	rewrite_includes = TRUE
) {
	qmd <- match.arg(qmd)

	if (!file.exists(markdown_file)) {
		cli::cli_abort("File not found: {.file {markdown_file}}", class = "knittogether_error")
	}

	lines <- readLines(markdown_file, warn = FALSE)

	# Split points outside code chunks and YAML
	split_idx <- which(grepl(split_pattern, lines) & !.code_or_yaml_lines(lines))
	if (length(split_idx) == 0) {
		cli::cli_abort(
			"No lines in {.file {markdown_file}} match {.arg split_pattern} {.val {split_pattern}}.",
			class = "knittogether_error"
		)
	}

	# Content before the first split point (for example YAML front matter) is not part of any section. Keep it in its
	# own file rather than dropping it.
	preamble_lines <- if (split_idx[1] > 1) lines[seq_len(split_idx[1] - 1)] else character()

	split_idx <- c(split_idx, length(lines) + 1)

	sections <- lapply(seq_len(length(split_idx) - 1), function(i) {
		lines[split_idx[i]:(split_idx[i + 1] - 1)]
	})

	headers <- trimws(sub("^#+[ \t]*", "", vapply(sections, `[[`, "", 1)))

	slugify <- function(x) {
		x <- gsub("[^a-z0-9]+", "-", tolower(x))
		gsub("(^-|-$)", "", x)
	}

	# Section folders come from the headings. Empty slugs get a name, and repeated headings get a numeric suffix so
	# that two sections with the same heading don't write to the same folder.
	slugs <- slugify(headers)
	slugs[!nzchar(slugs)] <- "section"
	# Position of each slug among those with the same name (1 for the first, 2 for the second, ...)
	repeat_n <- vapply(seq_along(slugs), function(i) sum(slugs[seq_len(i)] == slugs[i]), integer(1))
	slugs <- ifelse(repeat_n > 1, paste0(slugs, "-", repeat_n), slugs)

	if (is.null(output_dir)) {
		output_dirs <- slugs
	} else if (length(output_dir) == 1) {
		# One parent folder: each section gets its own subfolder inside it
		output_dirs <- file.path(output_dir, slugs)
	} else {
		if (length(output_dir) != length(sections)) {
			cli::cli_abort(
				"{.arg output_dir} has {length(output_dir)} folders but the file has {length(sections)} sections.",
				class = "knittogether_error"
			)
		}
		output_dirs <- output_dir
	}

	source_dir <- dirname(markdown_file)

	preamble_path <- NULL
	if (any(nzchar(trimws(preamble_lines)))) {
		preamble_path <- file.path(source_dir, "split_preamble.md")
		writeLines(preamble_lines, preamble_path)
		cli::cli_inform(
			"Content before the first split point was saved to {.file {preamble_path}} rather than dropped."
		)
	}

	output_paths <- character(length(sections))

	for (i in seq_along(sections)) {
		dir <- output_dirs[i]
		dir.create(dir, recursive = TRUE, showWarnings = FALSE)

		section <- sections[[i]]
		title <- headers[i]

		md_body <- if (qmd == "none") section else section[-1]

		if (qmd != "none" && isTRUE(rewrite_includes)) {
			md_body <- .rewrite_include_paths(md_body, .relative_path(dir, source_dir))
		}

		yaml <- c("---", paste0("title: ", .yaml_string(title)), paste0("order: ", i), "---", "")

		if (qmd == "embed") {
			out <- file.path(dir, "index.qmd")
			writeLines(c(yaml, md_body), out)
		} else {
			out <- file.path(dir, "output.md")
			writeLines(md_body, out)

			if (qmd == "separate") {
				writeLines(c(yaml, "{{< include output.md >}}"), file.path(dir, "index.qmd"))
			}
		}

		output_paths[i] <- out
	}

	c(preamble_path, output_paths)
}

#' Rewrite relative include paths (internal)
#'
#' Puts `prefix` in front of each relative path in `{{< include ... >}}`. Absolute paths, paths from the project
#' root (starting with `/`) and URLs are left alone.
#'
#' @param lines Character vector of lines.
#' @param prefix Relative path from the new file's folder to the source file's folder, e.g. `"../.."`.
#' @keywords internal
#' @noRd
.rewrite_include_paths <- function(lines, prefix) {
	if (identical(prefix, ".") || !nzchar(prefix)) {
		return(lines)
	}

	include_re <- "\\{\\{<\\s*include\\s+([^ >]+)\\s*>\\}\\}"
	m <- gregexpr(include_re, lines, perl = TRUE)
	regmatches(lines, m) <- lapply(regmatches(lines, m), function(found) {
		vapply(
			found,
			function(shortcode) {
				path <- sub(include_re, "\\1", shortcode, perl = TRUE)
				if (grepl("^(/|[A-Za-z]:|[a-z]+://)", path)) {
					return(shortcode)
				}
				paste0("{{< include ", prefix, "/", path, " >}}")
			},
			character(1),
			USE.NAMES = FALSE
		)
	})
	lines
}

#' Relative path from one folder to another (internal)
#'
#' @param from,to Folder paths. They need not exist.
#' @return A path such as `"../.."` or `"../src"`, or `"."` if they are the same folder.
#' @keywords internal
#' @noRd
.relative_path <- function(from, to) {
	parts <- function(x) {
		x <- normalizePath(x, winslash = "/", mustWork = FALSE)
		strsplit(x, "/", fixed = TRUE)[[1]]
	}
	from_parts <- parts(from)
	to_parts <- parts(to)

	same <- if (.Platform$OS.type == "windows") function(a, b) tolower(a) == tolower(b) else `==`
	n <- min(length(from_parts), length(to_parts))
	common <- 0L
	while (common < n && same(from_parts[common + 1L], to_parts[common + 1L])) {
		common <- common + 1L
	}

	up <- rep("..", length(from_parts) - common)
	down <- to_parts[seq_len(length(to_parts) - common) + common]
	rel <- c(up, down)
	if (!length(rel)) "." else paste(rel, collapse = "/")
}

#' Quote a string for YAML (internal)
#'
#' Wraps the value in double quotes, escaping backslashes and double quotes, so titles containing `"` or `\`
#' don't break the front matter.
#' @keywords internal
#' @noRd
.yaml_string <- function(x) {
	x <- gsub("\\\\", "\\\\\\\\", x)
	x <- gsub("\"", "\\\\\"", x)
	paste0("\"", x, "\"")
}
