#' Convert a Word or PowerPoint file to Markdown
#'
#' @description
#' Uses Pandoc to turn a `.docx` or `.pptx` file into Markdown, keeping headings, lists, tables, footnotes and
#' citations, and saving the images into a `media/` folder. Run [clean_markdown()] on the result next.
#'
#' @param input_file
#'   Path to the `.docx` or `.pptx` file.
#' @param markdown_file
#'   Path for the Markdown file. Defaults to `"markdown_output.md"`.
#' @param media_base_dir
#'   Folder to save images in. Pandoc creates a `media/` folder inside it, but only if the document has images.
#'   Defaults to `"."`, the working directory. Use `NULL` to skip saving images.
#' @param pandoc_args
#'   Extra Pandoc arguments, as a string or character vector, for example `"--wrap=none"`, or `"-t gfm"` for tables
#'   with long text. They are passed to Pandoc as written, so quote any path inside them yourself. Some Markdown
#'   flavours add escaping to citations, which `clean_markdown(clean_citations = TRUE)` removes. Defaults to `NULL`.
#' @param pandoc_version
#'   Which Pandoc to use, passed to `pandoc::pandoc_run()`. Defaults to `"default"`. If that Pandoc is missing or
#'   older than 3.8.3 (needed for PowerPoint), the one bundled with RStudio, Positron or Quarto is used instead.
#' @param track_changes
#'   What to do with tracked changes and comments in a Word document:
#'   * `"accept"` (the default) applies every tracked change, as Word's "Accept All" would. Comments are dropped.
#'   * `"reject"` undoes every tracked change. Comments are dropped.
#'   * `"all"` keeps the changes and comments for you to review, written as
#'     [CriticMarkup](https://fletcher.github.io/MultiMarkdown-6/syntax/critic.html): `{++added++}`, `{--deleted--}`,
#'     and `{==commented text==}{>>Author: comment<<}`. Resolve them before rendering with
#'     `clean_markdown(criticmarkup = "accept")` or `"reject"`, or by editing the Markdown.
#'
#'   This approach, and the Lua filter that writes the CriticMarkup, are adapted from the
#'   [redoc](https://github.com/tribalxg/redoc) package by Noam Ross.
#' @param verbose
#'   Logical. If `TRUE`, print the Pandoc command and where images were saved. Defaults to `FALSE`.
#' @param overwrite
#'   Logical. If `FALSE`, stop rather than write over an existing `markdown_file`. Defaults to `TRUE`. Use
#'   [timestamped_path()] to keep earlier versions.
#'
#' @return
#'   Invisibly, a list with `markdown_file` (the path to the Markdown) and `media_dir` (the path to the `media/`
#'   folder, or `NULL` if no images were saved).
#'
#' @examples
#' \dontrun{
#' convert_markdown("draft.docx", markdown_file = "draft.md")
#' convert_markdown("slides.pptx", markdown_file = "slides.md", media_base_dir = "slides")
#'
#' # Keep the writer's tracked changes and comments for review
#' convert_markdown("draft.docx", markdown_file = "draft.md", track_changes = "all")
#' }
#'
#' @family workflow
#' @export
convert_markdown <- function(
	input_file,
	markdown_file = "markdown_output.md",
	media_base_dir = ".",
	pandoc_args = NULL,
	pandoc_version = "default",
	track_changes = c("accept", "reject", "all"),
	verbose = FALSE,
	overwrite = TRUE
) {
	track_changes <- match.arg(track_changes)

	# Check inputs and dependencies
	if (!file.exists(input_file)) {
		cli::cli_abort("File not found: {.file {input_file}}", class = "knittogether_error")
	}
	check_overwrite(markdown_file, overwrite)

	ext <- tolower(tools::file_ext(input_file))
	if (!ext %in% c("docx", "pptx")) {
		cli::cli_abort(
			"{.arg input_file} must be a .docx or .pptx file, not {.file {input_file}}.",
			class = "knittogether_error"
		)
	}

	pandoc <- .resolve_pandoc(pandoc_version)

	if (identical(ext, "pptx") && pandoc$ver < .pandoc_min_version()) {
		cli::cli_warn(c(
			"!" = "The {.str {as.character(pandoc_version)}} pandoc version selected ({.val {as.character(pandoc$ver)}}) is below that required {.val 3.8.3} for .pptx file conversion.",
			"i" = "This may result in failures or unexpected outputs",
			">" = "You can update your version of pandoc using the {.pkg pandoc} package and running {.run pandoc::pandoc_install()}.\nYou may need to tell R about this new version by running {.run pandoc::pandoc_activate()}."
		))
	}

	media_base_dir_abs <- if (!is.null(media_base_dir)) normalizePath(media_base_dir, mustWork = FALSE) else NULL

	# Both ways of running Pandoc end in system2(), which does not quote arguments, so every path is quoted here.
	# `pandoc_args` is passed as written, so that "-t gfm" stays two arguments.
	pandoc_cmd <- c(
		shQuote(input_file),
		"-o",
		shQuote(markdown_file),
		if (!is.null(media_base_dir)) paste0("--extract-media=", shQuote(media_base_dir)),
		.track_changes_args(track_changes),
		pandoc_args
	)

	if (verbose) {
		cli::cli_inform("Running pandoc with: {.code {paste(pandoc_cmd, collapse = ' ')}}")
	}

	if (is.null(pandoc$binary)) {
		pandoc::pandoc_run(pandoc_cmd, version = pandoc_version)
	} else {
		status <- system2(pandoc$binary, pandoc_cmd)
		if (!identical(status, 0L)) {
			cli::cli_abort(
				"Pandoc ({.file {pandoc$binary}}) failed with status {status}.",
				class = "knittogether_error"
			)
		}
	}

	media_path <- NULL
	if (!is.null(media_base_dir_abs)) {
		candidates <- c(
			file.path(media_base_dir_abs, "media"),
			file.path(media_base_dir_abs, "ppt", "media"),
			file.path(media_base_dir_abs, "docx", "media")
		)
		existing <- candidates[dir.exists(candidates)]
		if (length(existing) > 0) {
			media_path <- existing[[1]]
		}
	}

	if (verbose && !is.null(media_path)) {
		cli::cli_inform("Images saved to {.file {media_path}}.")
	}

	invisible(list(markdown_file = markdown_file, media_dir = media_path))
}

#' Pandoc arguments for a `track_changes` choice (internal)
#'
#' `"all"` also runs the CriticMarkup Lua filter adapted from redoc.
#'
#' @keywords internal
#' @noRd
.track_changes_args <- function(track_changes) {
	args <- paste0("--track-changes=", track_changes)
	if (identical(track_changes, "all")) {
		lua <- system.file("lua-filters", "criticmarkup.lua", package = "knittogether")
		args <- c(args, paste0("--lua-filter=", shQuote(lua)))
	}
	args
}
