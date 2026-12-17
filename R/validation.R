#' Generate a quality check log for placeholder replacements (developer utility)
#'
#' @description
#' Internal developer-facing utility used by [replace_placeholders()] to compare current
#' placeholder code content against the latest logged state (CSV) and record
#' change metadata. Optionally generates an HTML report (Quarto + reactable)
#' from the same CSV.
#'
#' @param code_content
#'    A named list of content specifications and scalars, typically from `placeholder_map()`.
#' @param validation_path
#'    Directory where outputs are saved (CSV, HTML). Defaults to `"validation"`.
#' @param log_file
#'    CSV log file name (within `validation_path`) to be generated and to read (if already exists). If `NULL` the log
#'    is not generated. Defaults to `"quality_log.csv"`.
#' @param html_file
#'    HTML report file name (within `validation_path`) to be generated. If this already exists it will be overwritten.
#'     If `NULL` the report is not generated. Default: `"validation.html"`.
#'
#' @return Invisibly returns the current validation data frame (including change flags).
#' @keywords internal
#' @noRd
generate_quality_check <- function(
	code_content,
	validation_path = "validation",
	log_file = "quality_log.csv",
	html_file = "validation.html"
) {
	validation_path <- normalizePath(validation_path, winslash = "/", mustWork = FALSE)

	# Create the validation directory if we will write anything there
	if (!is.null(log_file) || !is.null(html_file)) {
		dir.create(validation_path, recursive = TRUE, showWarnings = FALSE)
	}

	if (!is.null(log_file)) {
		log_file <- file.path(validation_path, basename(log_file))
	}
	if (!is.null(html_file)) {
		html_file <- file.path(validation_path, basename(html_file))
	}

	timestamp <- format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z")

	# Split scalars vs non-scalars
	id_scalars <- vapply(code_content, function(item) is.atomic(item) && length(item) == 1, logical(1))
	scalars <- code_content[id_scalars]
	nonscalar <- code_content[!id_scalars]

	hash_str <- function(x) rlang::hash(paste0(x, collapse = ""))

	empty_row <- data.frame(
		timestamp = character(),
		placeholder_id = character(),
		description = character(),
		content_type = character(),
		output_mode = character(),
		content_preview = character(),
		content_full = character(),
		code_hash = character(),
		stringsAsFactors = FALSE
	)

	# Rows for content specs
	rows <- lapply(nonscalar, function(s) {
		id <- s$placeholder_id %||% s$id %||% NA_character_
		content_str <- if (is.null(s$content_expr)) NA_character_ else .deparse1(s$content_expr)

		data.frame(
			timestamp = timestamp,
			placeholder_id = as.character(id),
			description = as.character(s$description %||% NA_character_),
			content_type = as.character(s$content_type %||% NA_character_),
			output_mode = as.character(s$output_mode %||% NA_character_),
			content_preview = substr(content_str, 1, 400),
			content_full = content_str,
			code_hash = hash_str(content_str),
			stringsAsFactors = FALSE
		)
	})

	# Rows for plain values
	scalar_rows <- lapply(names(scalars), function(name) {
		val_chr <- as.character(scalars[[name]])
		data.frame(
			timestamp = timestamp,
			placeholder_id = name,
			description = NA_character_,
			content_type = NA_character_,
			output_mode = NA_character_,
			content_preview = substr(val_chr, 1, 400),
			content_full = val_chr,
			code_hash = hash_str(val_chr),
			stringsAsFactors = FALSE
		)
	})

	df_current <- do.call(rbind, c(list(empty_row), unname(rows), scalar_rows))

	# Last-known hash per placeholder from the existing log, if any
	df_prev <- data.frame(placeholder_id = character(), code_hash.prev = character(), stringsAsFactors = FALSE)
	if (!is.null(log_file) && file.exists(log_file)) {
		df_log <- tryCatch(
			utils::read.csv(log_file, stringsAsFactors = FALSE, colClasses = "character"),
			error = function(e) {
				cli::cli_alert_warning("Existing log file could not be read; treating as empty log.")
				data.frame()
			}
		)

		required_cols <- c("timestamp", "placeholder_id", "code_hash")
		missing_cols <- setdiff(required_cols, names(df_log))

		if (length(missing_cols)) {
			# New rows can't be appended under a different header, so start a new log and keep the old one
			backup <- paste0(log_file, ".bak")
			file.rename(log_file, backup)
			cli::cli_alert_warning(
				"Existing log file is missing required columns ({paste(missing_cols, collapse = ', ')}). Starting a new log; the old one was moved to {.file {backup}}."
			)
		} else {
			# Latest row per placeholder
			df_log <- df_log[order(df_log$timestamp, decreasing = TRUE), , drop = FALSE]
			df_log <- df_log[!duplicated(df_log$placeholder_id), , drop = FALSE]
			df_prev <- data.frame(
				placeholder_id = df_log$placeholder_id,
				code_hash.prev = df_log$code_hash,
				stringsAsFactors = FALSE
			)
		}
	}

	# Mark new and changed content
	prev_hash <- df_prev$code_hash.prev[match(df_current$placeholder_id, df_prev$placeholder_id)]
	df_compare <- df_current
	df_compare$changed_code <- is.na(prev_hash) | df_compare$code_hash != prev_hash
	df_compare$change_summary <- ifelse(df_compare$changed_code, "code", "none")
	df_compare <- df_compare[, c(
		"timestamp",
		"placeholder_id",
		"description",
		"content_type",
		"output_mode",
		"content_preview",
		"code_hash",
		"changed_code",
		"change_summary"
	)]
	rownames(df_compare) <- NULL

	# Append to CSV log (create if missing) unless log_file is NULL
	if (!is.null(log_file)) {
		if (!file.exists(log_file)) {
			utils::write.csv(df_compare, log_file, row.names = FALSE)
		} else {
			utils::write.table(df_compare, log_file, sep = ",", row.names = FALSE, col.names = FALSE, append = TRUE)
		}
	}

	# Optionally render the HTML report
	if (!is.null(html_file)) {
		report_pkgs <- c("quarto", "reactable", "withr")
		if (is.null(log_file)) {
			cli::cli_alert_warning("The HTML report is made from the CSV log, so it is skipped when {.arg log_file} is NULL.")
		} else if (!rlang::is_installed(report_pkgs)) {
			cli::cli_alert_warning(
				"Skipping the HTML report: it needs the {.pkg quarto}, {.pkg reactable} and {.pkg withr} packages."
			)
		} else {
			template <- system.file("templates", "quality_log.qmd", package = "knittogether")
			qmd_text <- readLines(template, warn = FALSE)
			qmd_text <- sub("QUALITY_LOG_PLACEHOLDER", basename(log_file), qmd_text, fixed = TRUE)
			qmd_path <- file.path(validation_path, "quality_log.qmd")
			writeLines(qmd_text, qmd_path)

			# Render within validation_path so all relative paths work. The Markdown has already been written, so a
			# failed report is a warning, not an error.
			tryCatch(
				withr::with_dir(validation_path, {
					quarto::quarto_render(input = basename(qmd_path), output_file = basename(html_file), quiet = TRUE)
				}),
				error = function(e) {
					cli::cli_warn(c(
						"!" = "The HTML validation report could not be rendered. The CSV log was still written.",
						"i" = conditionMessage(e)
					))
				}
			)
		}
	}

	invisible(df_compare)
}
