#' Round folders: a copy of every stage of one run of run_workflow() (internal)
#'
#' Each run of [run_workflow()] can keep a copy of every file it reads and writes in a folder of its own, so the
#' stages can be compared later. The folder sits beside the Markdown file, inside `rounds_dir`, which is `_rounds` by
#' default. Quarto ignores folders whose names start with `_`, so the copies aren't rendered as pages of a project.
#' Each round is named after the Markdown file and the time it started, for example
#' `_rounds/report_20261217_103000/`.
#'
#' @name rounds
#' @keywords internal
#' @noRd
NULL

# File names inside a round folder. The extension of the returned, filled and rendered files is added when they are
# copied in.
.round_files <- list(
	returned = "01_returned",
	converted = "02_converted.md",
	cleaned = "03_cleaned.md",
	filled = "04_filled",
	rendered = "05_rendered"
)

#' Is a path absolute? (internal)
#' @noRd
.is_absolute_path <- function(path) {
	grepl("^(/|~|[A-Za-z]:[/\\\\]|\\\\\\\\)", path)
}

#' Create the folder for a new round (internal)
#'
#' @param rounds_dir Folder that holds the rounds. A relative path is taken from the folder of `markdown_file`.
#' @param round_name Name of this round's folder. `NULL` gives `<markdown file name>_<date>_<time>`.
#' @param markdown_file The Markdown file the run writes.
#' @param overwrite If `FALSE`, stop when a named round folder already has files in it.
#' @return The path to the round folder, which now exists.
#' @noRd
.start_round <- function(rounds_dir, round_name, markdown_file, overwrite = TRUE) {
	if (!is.character(rounds_dir) || length(rounds_dir) != 1L || !nzchar(rounds_dir)) {
		cli::cli_abort(
			"{.arg rounds_dir} must be a single folder path, or {.code NULL} to keep no copies.",
			class = "knittogether_error"
		)
	}
	parent <- if (.is_absolute_path(rounds_dir)) rounds_dir else file.path(dirname(markdown_file), rounds_dir)

	if (is.null(round_name)) {
		stem <- tools::file_path_sans_ext(basename(markdown_file))
		# timestamped_path() adds a counter if a folder for this second already exists
		round <- timestamped_path(file.path(parent, stem))
	} else {
		if (!is.character(round_name) || length(round_name) != 1L || !nzchar(round_name) || grepl("[/\\\\]", round_name)) {
			cli::cli_abort(
				"{.arg round_name} must be a single folder name, without slashes.",
				class = "knittogether_error"
			)
		}
		round <- file.path(parent, round_name)
		if (!isTRUE(overwrite) && dir.exists(round) && length(list.files(round, all.files = TRUE, no.. = TRUE))) {
			cli::cli_abort(
				c(
					"The round folder {.file {round}} already has files in it and overwrite = FALSE.",
					"i" = "Choose another {.arg round_name}, or leave it out to get a new folder named by the time."
				),
				class = "knittogether_error"
			)
		}
	}

	dir.create(round, recursive = TRUE, showWarnings = FALSE)
	round
}

#' Copy a file into a round folder (internal)
#'
#' @param from The file to copy. Nothing is copied if it doesn't exist.
#' @param round The round folder, or `NULL` (no round kept) to copy nothing.
#' @param stage One of the names of `.round_files`.
#' @return The path of the copy, or `NULL` if nothing was copied.
#' @noRd
.save_stage <- function(from, round, stage) {
	if (is.null(round) || is.null(from) || !file.exists(from) || dir.exists(from)) {
		return(NULL)
	}
	name <- .round_files[[stage]]
	if (!nzchar(tools::file_ext(name))) {
		ext <- tools::file_ext(from)
		name <- paste0(name, if (nzchar(ext)) paste0(".", ext) else "")
	}
	to <- file.path(round, name)
	file.copy(from, to, overwrite = TRUE)
	to
}

#' Copy the images a conversion saved into a round folder (internal)
#'
#' Looks where [convert_markdown()] puts images (`media/`, `ppt/media/` or `docx/media/` inside `media_base_dir`)
#' and copies the first folder it finds to `media/` in the round, so later rounds can't overwrite them.
#'
#' @return The path of the copy, or `NULL` if there were no images or no round is kept (`round = NULL`).
#' @noRd
.save_media <- function(media_base_dir, round) {
	found <- if (!is.null(round)) .find_media_dir(media_base_dir)
	if (is.null(found)) {
		return(NULL)
	}
	to <- file.path(round, "media")
	dir.create(to, showWarnings = FALSE)
	files <- list.files(found, full.names = TRUE, recursive = TRUE)
	rel <- substring(files, nchar(found) + 2L)
	for (d in unique(dirname(file.path(to, rel)))) {
		dir.create(d, recursive = TRUE, showWarnings = FALSE)
	}
	file.copy(files, file.path(to, rel), overwrite = TRUE)
	to
}

#' Render a Quarto document and copy its output into a round folder (internal)
#'
#' @param render Path to the Quarto document to render (the one that includes the filled Markdown).
#' @param round The round folder, or `NULL` to render without keeping a copy.
#' @return The paths of the copies, invisibly.
#' @noRd
.render_round <- function(render, round) {
	if (!is.character(render) || length(render) != 1L || !file.exists(render)) {
		cli::cli_abort("{.arg render} must be the path to a Quarto document that exists.", class = "knittogether_error")
	}
	rlang::check_installed("quarto", reason = "to render the document.")

	started <- Sys.time()
	quarto::quarto_render(render, quiet = TRUE, as_job = FALSE)

	if (is.null(round)) {
		return(invisible(character()))
	}

	# quarto_render() doesn't return the output path, so look for files next to the document with its name and an
	# output extension that were written by this render
	stem <- tools::file_path_sans_ext(basename(render))
	candidates <- file.path(dirname(render), paste0(stem, ".", c("docx", "pptx", "html", "pdf")))
	candidates <- candidates[file.exists(candidates)]
	outputs <- candidates[file.info(candidates)$mtime >= started - 1]

	if (!length(outputs)) {
		cli::cli_warn(c(
			"!" = "The render finished, but no output file was found next to {.file {render}}.",
			"i" = "Copy the rendered file into {.file {round}} as {.file {(.round_files$rendered)}.docx} (or .pptx) yourself."
		))
		return(invisible(character()))
	}
	invisible(vapply(outputs, function(o) .save_stage(o, round, "rendered"), character(1), USE.NAMES = FALSE))
}

#' Find the round before this one (internal)
#'
#' Rounds named by `.start_round()` end in `_<YYYYmmdd>_<HHMMSS>`, sometimes followed by a counter. The previous
#' round is the folder beside `round`, for the same Markdown file, with the latest time before this one. A round
#' the user named themselves counts as the newest, and the one before it is the latest timed round in the folder,
#' whichever Markdown file that was for.
#'
#' @return The path to the previous round folder, or `NULL` if there isn't one.
#' @noRd
.previous_round <- function(round) {
	pattern <- "^(.*)_([0-9]{8}_[0-9]{6})(_([0-9]+))?$"
	parse <- function(names) {
		m <- regmatches(names, regexec(pattern, names))
		data.frame(
			name = names,
			stem = vapply(m, function(x) if (length(x)) x[2] else NA_character_, character(1)),
			key = vapply(
				m,
				function(x) {
					if (!length(x)) {
						return(NA_character_)
					}
					counter <- if (nzchar(x[5])) as.integer(x[5]) else 1L
					paste0(x[3], "_", sprintf("%06d", counter))
				},
				character(1)
			),
			stringsAsFactors = FALSE
		)
	}

	siblings <- basename(list.dirs(dirname(round), full.names = TRUE, recursive = FALSE))
	siblings <- setdiff(siblings, basename(round))
	if (!length(siblings)) {
		return(NULL)
	}
	others <- parse(siblings)
	others <- others[!is.na(others$key), , drop = FALSE]

	this <- parse(basename(round))
	if (!is.na(this$key)) {
		others <- others[others$stem == this$stem & others$key < this$key, , drop = FALSE]
	}
	if (!nrow(others)) {
		return(NULL)
	}
	file.path(dirname(round), others$name[order(others$key, decreasing = TRUE)[1]])
}
