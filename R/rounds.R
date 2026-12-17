#' Round folders: a copy of every stage of one round (internal)
#'
#' A round is one trip of the document to the writer and back: the file they return, and everything made from it.
#' [run_workflow()] keeps a copy of every file a round reads and writes in a folder of its own, so the stages can be
#' compared later. The folder sits beside the Markdown file, inside `rounds_dir`, which is `_rounds` by default.
#' Quarto ignores folders whose names start with `_`, so the copies aren't rendered as pages of a project. Each
#' round is named after the Markdown file and the time it started, for example `_rounds/report_20261217_103000/`.
#'
#' Running [run_workflow()] again on the same returned file, for example after fixing your code, is the same round,
#' so it refreshes that round's folder rather than starting a new one.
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

#' Create or refresh the folder for this round (internal)
#'
#' A new round gets a new folder. A run on the same returned file as the latest round for this Markdown file is
#' the same round, so its folder is refreshed (see `.clear_round()`). A folder named with `round_name` that already
#' has files is refreshed too, with a warning if it held a different returned file.
#'
#' @param rounds_dir Folder that holds the rounds. A relative path is taken from the folder of `markdown_file`.
#' @param round_name Name of this round's folder. `NULL` gives `<markdown file name>_<date>_<time>`.
#' @param markdown_file The Markdown file the run writes.
#' @param returned_file The writer's file this run converts.
#' @param overwrite If `FALSE`, stop rather than refresh a round folder that already has files in it.
#' @return The path to the round folder, which now exists.
#' @noRd
.start_round <- function(rounds_dir, round_name, markdown_file, returned_file = NULL, overwrite = TRUE) {
	if (!is.character(rounds_dir) || length(rounds_dir) != 1L || !nzchar(rounds_dir)) {
		cli::cli_abort(
			"{.arg rounds_dir} must be a single folder path, or {.code NULL} to keep no copies.",
			class = "knittogether_error"
		)
	}
	parent <- if (.is_absolute_path(rounds_dir)) rounds_dir else file.path(dirname(markdown_file), rounds_dir)
	refuse <- function(round, why) {
		cli::cli_abort(
			c(
				"{.file {round}} {why}, and overwrite = FALSE, so it wasn't refreshed.",
				"i" = "Set {.code overwrite = TRUE} to refresh it, or give a new {.arg round_name}."
			),
			class = "knittogether_error",
			call = rlang::caller_env(2)
		)
	}

	if (is.null(round_name)) {
		stem <- tools::file_path_sans_ext(basename(markdown_file))
		latest <- .latest_round(parent, stem)
		if (!is.null(latest) && .same_returned(latest, returned_file)) {
			if (!isTRUE(overwrite)) {
				refuse(latest, "is already the round for this returned file")
			}
			.clear_round(latest)
			cli::cli_inform(
				c("i" = "Same returned file as {.file {latest}}, so this run refreshes that round."),
				class = "knittogether_round_refreshed"
			)
			return(latest)
		}
		# timestamped_path() adds a counter if a folder for this second already exists
		round <- timestamped_path(file.path(parent, stem))
	} else {
		if (!is.character(round_name) || length(round_name) != 1L || !nzchar(round_name) || grepl("[/\\\\]", round_name)) {
			cli::cli_abort("{.arg round_name} must be a single folder name, without slashes.", class = "knittogether_error")
		}
		round <- file.path(parent, round_name)
		if (dir.exists(round) && length(list.files(round, all.files = TRUE, no.. = TRUE))) {
			if (!isTRUE(overwrite)) {
				refuse(round, "already has files in it")
			}
			# Only a folder that holds a returned file holds a round. Other files, such as your own notes, are left alone
			# by .clear_round(), so there's nothing to warn about.
			if (length(.kept_returned(round)) && !.same_returned(round, returned_file)) {
				cli::cli_warn(
					c(
						"!" = "The round folder {.file {round}} holds a round for a different returned file. Its stages are replaced.",
						"i" = "Its {.file report.csv} is kept, with this run added. Leave out {.arg round_name} to start a new folder named by the time."
					),
					class = "knittogether_round_reused"
				)
			}
			.clear_round(round)
		}
	}

	dir.create(round, recursive = TRUE, showWarnings = FALSE)
	round
}

#' Remove what a round's earlier run made, before the round is run again (internal)
#'
#' Every stage is made again, so an old copy left behind, such as a render from a run that rendered when this one
#' doesn't, would be checked as part of the round. `report.csv` is kept: each run adds to it, so it holds the
#' round's history. Files the package doesn't make are left alone.
#'
#' @noRd
.clear_round <- function(round) {
	made <- list.files(round, pattern = "^(0[1-5]_.*|media|report\\.html|report_files)$", full.names = TRUE)
	unlink(made, recursive = TRUE)
	invisible(made)
}

#' Is `returned_file` the same file as the one kept in a round folder? (internal)
#'
#' Compared by content, so a copy saved under another name, or saved again unchanged, counts as the same.
#' @return `FALSE` if either file is missing.
#' @noRd
.same_returned <- function(round, returned_file) {
	kept <- .kept_returned(round)
	if (length(kept) != 1L || is.null(returned_file) || !file.exists(returned_file)) {
		return(FALSE)
	}
	identical(rlang::hash_file(kept), rlang::hash_file(returned_file))
}

#' The copy of the writer's file kept in a round folder, `01_returned.docx` or `.pptx` (internal)
#' @return Its path, or `character()` if the folder has none.
#' @noRd
.kept_returned <- function(round) {
	list.files(round, pattern = paste0("^", .round_files$returned, "\\."), full.names = TRUE)
}

#' Timed round folders: their name, the Markdown file they're for (`stem`) and a sortable time (`key`) (internal)
#'
#' Folders named by `.start_round()` end in `_<YYYYmmdd>_<HHMMSS>`, sometimes followed by a counter. Other names get
#' `NA`.
#' @noRd
.parse_round_names <- function(names) {
	m <- regmatches(names, regexec("^(.*)_([0-9]{8}_[0-9]{6})(_([0-9]+))?$", names))
	data.frame(
		name = names,
		stem = vapply(m, function(x) if (length(x)) x[2] else NA_character_, character(1)),
		key = vapply(
			m,
			function(x) {
				if (length(x)) paste0(x[3], "_", sprintf("%06d", if (nzchar(x[5])) as.integer(x[5]) else 1L)) else NA_character_
			},
			character(1)
		),
		stringsAsFactors = FALSE
	)
}

#' When each round started, in seconds, for ordering rounds named by time and by the user together (internal)
#'
#' A timed round's time is in its name, and a counter added in the same second puts it a little later. A round named
#' by the user started when its copy of the writer's file was made: `file.copy()` doesn't keep the original's time.
#'
#' @param parent The folder holding the rounds.
#' @param rounds The result of `.parse_round_names()`.
#' @return A numeric vector, `NA` for a named round with no copy of the writer's file.
#' @noRd
.round_start <- function(parent, rounds) {
	vapply(
		seq_len(nrow(rounds)),
		function(i) {
			if (!is.na(rounds$key[i])) {
				time <- as.numeric(as.POSIXct(substr(rounds$key[i], 1L, 15L), format = "%Y%m%d_%H%M%S"))
				return(time + as.integer(substring(rounds$key[i], 17L)) * 1e-6)
			}
			returned <- .kept_returned(file.path(parent, rounds$name[i]))
			if (length(returned)) as.numeric(file.mtime(returned[[1]])) else NA_real_
		},
		numeric(1)
	)
}

#' The latest timed round folder for a Markdown file, or `NULL` (internal)
#' @noRd
.latest_round <- function(parent, stem) {
	if (!dir.exists(parent)) {
		return(NULL)
	}
	rounds <- .parse_round_names(basename(list.dirs(parent, recursive = FALSE)))
	rounds <- rounds[!is.na(rounds$key) & rounds$stem == stem, , drop = FALSE]
	if (!nrow(rounds)) {
		return(NULL)
	}
	file.path(parent, rounds$name[order(rounds$key, decreasing = TRUE)[1]])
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
	# Outside RStudio and Positron, the quarto package can miss the Quarto they come with
	.local_quarto_path()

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
#' For a timed round, the previous round is the folder beside it, for the same Markdown file, with the latest time
#' before this one.
#'
#' A round named with `round_name` has no time in its name, so the time it started is when its copy of the writer's
#' file was made. Its previous round is the one beside it that started last before that, timed or named, whichever
#' Markdown file it was for. A named round with no copy of the writer's file yet counts as the newest. Without this,
#' a run of named rounds would never be compared with each other.
#'
#' A folder holding the same returned file as `round` is part of the same round, not the one before, so it's
#' skipped: comparing with it would compare the writer's file with output they were never sent.
#'
#' @return The path to the previous round folder, or `NULL` if there isn't one.
#' @noRd
.previous_round <- function(round) {
	parent <- dirname(round)
	siblings <- setdiff(basename(list.dirs(parent, full.names = TRUE, recursive = FALSE)), basename(round))
	if (!length(siblings)) {
		return(NULL)
	}
	others <- .parse_round_names(siblings)
	this <- .parse_round_names(basename(round))
	if (!is.na(this$key)) {
		# Timed: only earlier timed rounds of the same document
		others <- others[!is.na(others$key) & others$stem == this$stem & others$key < this$key, , drop = FALSE]
		order_by <- order(others$key, decreasing = TRUE)
	} else {
		others$start <- .round_start(parent, others)
		this_start <- .round_start(parent, this)
		others <- others[!is.na(others$start) & others$start < (if (is.na(this_start)) Inf else this_start), , drop = FALSE]
		order_by <- order(others$start, decreasing = TRUE)
	}
	returned <- .kept_returned(round)
	for (name in others$name[order_by]) {
		candidate <- file.path(dirname(round), name)
		if (length(returned) != 1L || !.same_returned(candidate, returned)) {
			return(candidate)
		}
	}
	NULL
}
