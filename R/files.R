#' Find the newest Word or PowerPoint file in a folder
#'
#' @description
#' Returns the path to the newest `.docx` or `.pptx` file in `dir`, so a workflow can pick up the latest version
#' a writer has saved. Lock files Word creates while a document is open (names starting with `~$`) are ignored.
#'
#' @param dir Folder to search. Defaults to the working directory.
#' @param base_name Optional. Only look at files whose names start with this text. For example, `"report"` matches
#'   `report.docx` and `report_1031.docx`.
#' @param ext File extensions to consider. Defaults to `c("docx", "pptx")`.
#'
#' @return The path to the newest matching file, as a character string. Errors if no file matches.
#' @family versions
#' @export
#'
#' @examples
#' \dontrun{
#' input <- latest_word_file("drafts", base_name = "report")
#' convert_markdown(input, markdown_file = "report.md")
#' }
latest_word_file <- function(dir = ".", base_name = NULL, ext = c("docx", "pptx")) {
	if (!dir.exists(dir)) {
		cli::cli_abort("Folder not found: {.file {dir}}", class = "knittogether_error")
	}

	pattern <- paste0("\\.(", paste(tolower(ext), collapse = "|"), ")$")
	files <- list.files(dir, full.names = TRUE)
	files <- files[grepl(pattern, tolower(basename(files)))]
	files <- files[!startsWith(basename(files), "~$")]

	if (!is.null(base_name)) {
		files <- files[startsWith(basename(files), base_name)]
	}

	if (length(files) == 0L) {
		exts <- paste(ext, collapse = " or ")
		starting <- if (!is.null(base_name)) paste0(" starting with '", base_name, "'") else ""
		cli::cli_abort("No {exts} file found in {.file {dir}}{starting}.", class = "knittogether_error")
	}

	mtimes <- file.info(files)$mtime
	files[which.max(mtimes)]
}

#' Add the date and time to a file name
#'
#' @description
#' Adds the current time to a file name, so `report.docx` becomes `report_20261127_093015.docx`. Each output is kept,
#' and nothing is written over. If a file with that name already exists, for example because two outputs were made
#' in the same second, a counter is added: `report_20261127_093015_2.docx`.
#'
#' @param path Path to the file the name is based on. Only its folder, base name and extension are used.
#' @param time The time to stamp. Defaults to now.
#' @param format A `strftime()` format for the stamp. Defaults to `"%Y%m%d_%H%M%S"`.
#'
#' @return A path that does not yet exist.
#' @family versions
#' @export
#'
#' @examples
#' \dontrun{
#' out <- timestamped_path("output/report.docx")
#' }
timestamped_path <- function(path, time = Sys.time(), format = "%Y%m%d_%H%M%S") {
	dir <- dirname(path)
	ext <- tools::file_ext(path)
	base <- tools::file_path_sans_ext(basename(path))
	stamp <- format(time, format)
	stem <- paste0(base, "_", stamp)

	candidate <- file.path(dir, paste0(stem, if (nzchar(ext)) paste0(".", ext) else ""))
	n <- 1L
	while (file.exists(candidate)) {
		n <- n + 1L
		candidate <- file.path(dir, paste0(stem, "_", n, if (nzchar(ext)) paste0(".", ext) else ""))
	}
	candidate
}

#' Warn before writing over an existing file the user named as `markdown_output` (internal)
#'
#' Writing in place, the default, is expected every round and isn't warned about. An `markdown_output` that already
#' exists is more likely a name reused by mistake, so it's written over with a warning rather than stopping.
#'
#' @param path The `markdown_output` given, or `NULL`.
#' @param input The file being read, which may be written over in place without a warning.
#' @keywords internal
#' @noRd
.warn_overwrite <- function(path, input) {
	if (!is.null(path) && file.exists(path) && !identical(normalizePath(path), normalizePath(input))) {
		cli::cli_warn(
			c(
				"!" = "{.file {path}} already exists, so it was written over.",
				"i" = "Use {.fn timestamped_path} for {.arg markdown_output} to keep earlier versions."
			),
			class = "knittogether_overwrite",
			call = rlang::caller_env()
		)
	}
	invisible(path)
}

#' Stop if an input file doesn't exist (internal)
#'
#' Checked up front, so the user sees which file is missing rather than a lower-level error from `readLines()` or
#' Pandoc part-way through.
#'
#' @keywords internal
#' @noRd
.check_file <- function(path) {
	if (!file.exists(path)) {
		cli::cli_abort("File not found: {.file {path}}", class = "knittogether_error", call = rlang::caller_env())
	}
	invisible(path)
}

#' The folder Pandoc saved images to (internal)
#'
#' Pandoc usually puts images in `media/`. Depending on its version and the input format, it has also used
#' `ppt/media/` and `docx/media/`, copying the folders inside the Office file. So each is tried.
#'
#' @param base The folder given to `--extract-media`.
#' @return The first of those folders that exists, or `NULL`.
#' @keywords internal
#' @noRd
.find_media_dir <- function(base) {
	if (is.null(base)) {
		return(NULL)
	}
	candidates <- file.path(base, c("media", file.path("ppt", "media"), file.path("docx", "media")))
	found <- candidates[dir.exists(candidates)]
	if (length(found)) found[[1]] else NULL
}

#' The path replace_placeholders() writes the filled Markdown to (internal)
#'
#' Shared with run_workflow(), which needs to know the file before it's written, to check it and to copy it into the
#' round folder.
#'
#' @param markdown_file The file being filled.
#' @param markdown_output The `markdown_output` argument, or `NULL`.
#' @param markdown_output_ext The extension to use when `markdown_output` is `NULL`, with or without its dot.
#' @keywords internal
#' @noRd
.filled_path <- function(markdown_file, markdown_output, markdown_output_ext) {
	markdown_output %||% paste0(sub("\\.[^.]+$", "", markdown_file), ".", tolower(sub("^\\.", "", markdown_output_ext)))
}
