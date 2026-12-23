#' Check every placeholder through each stage of a round
#'
#' @description
#' Makes a table with one row for each placeholder in the document, showing what happened to it at each stage of a
#' round: whether the writer's file still has it in an intact draft block, whether it was cleared and filled, and
#' whether the rendered document has its output. It also flags placeholders that moved, were copied, or whose output
#' changed, so you can check them before sending the next draft.
#'
#' [run_workflow()] makes this report at the end of each run, in the round folder. You can also run it yourself on a
#' round folder, or on any of the stage files.
#'
#' @section Stages:
#' * **Code**: the content for the placeholder is defined in `code_content`. Flagged if its code changed since the
#'   last report.
#' * **Returned**: the writer's file, converted. The placeholder is in an intact draft block, in the same place as in
#'   the previous round.
#' * **Cleaned**: back to a bare placeholder, ready to fill.
#' * **Filled**: replaced with its content, in a draft block.
#' * **Rendered**: the rendered document has output for it, with no R error. Only a Word or PowerPoint render is
#'   checked, because that's the file that goes back to the writer and is compared with next round. An HTML or
#'   PDF render is left as `not_run`, with a note saying why.
#'
#' Each stage is marked one of:
#' * `ok`.
#' * `warn`: worth a look. For example, it moved, was copied, its output changed, or a tracked change deletes it.
#' * `problem`: for example, it's missing, its draft block is broken, it has no content defined, or it wasn't
#'   filled.
#' * `not_run`: there's no file for that stage.
#'
#' To tell whether a placeholder is missing or has moved, the report compares with the previous round: its rendered
#' document if there is one, otherwise its filled Markdown.
#'
#' To tell whether an output changed, the report compares a fingerprint of it: a short code worked out from the
#' image file for a plot, or from the text for anything else. An image file can change even when the plot looks the
#' same, for example on another computer or when Word compresses pictures. So a changed output is only ever a
#' `warn`.
#'
#' @section Placeholders used more than once:
#' Each use of a placeholder gets a row of its own, numbered in the `occurrence` column. Each use is matched with
#' the same use in the previous round by the words right next to it, up to eight on each side, keeping their order.
#' So if the writer deletes the second of three, it's the second that is reported missing, along with the text it
#' used to sit between, and the other two are `ok`.
#'
#' A use only counts as moved when the word right next to it changed on both sides. An edit elsewhere in the
#' sentence isn't flagged, but the new text around it is shown in `context_now`.
#'
#' Two uses with the same words around them, such as the same phrase in two table cells, can't be told apart. They
#' are matched in order. The same happens when the text around them has been rewritten. The number reported missing
#' is still right, but the row may point at the wrong use.
#'
#' @section Columns:
#' * `placeholder`, `id` and `occurrence`: which use of which placeholder the row is about.
#' * `description` and `code`: from `code_content`.
#' * `code_status`, `returned_status`, `cleaned_status`, `filled_status` and `rendered_status`: the stages above.
#' * `overall`: the worst of those.
#' * `value`: its output in the rendered document. Empty if there's no rendered stage.
#' * `fingerprint`: the fingerprint of that output.
#' * `output_changed`: whether the output differs from the previous round's rendered document.
#' * `location`: the heading it sits under.
#' * `context_before` and `context_after`: the text either side of it in the previous round, or in the earliest
#'   stage there is.
#' * `context_now`: the text around it in the writer's file. Only filled in when it's different.
#' * `notes`: why a stage isn't `ok`, or anything else worth knowing, such as that the writer added the placeholder.
#'
#' @inheritParams replace_placeholders
#' @param code_content
#'    The content for each placeholder, as made by [placeholder_map()].
#' @param round_dir
#'    A round folder made by [run_workflow()]. Any stage file you don't give is taken from it, and the previous
#'    round is found beside it. If the folder has a rendered `.docx` or `.pptx` but no `05_rendered.md`, it's
#'    converted first. Defaults to `NULL`.
#' @param returned,cleaned,filled,rendered,previous
#'    Paths to the Markdown of each stage, to use instead of a round folder or as well as one. `previous` is the
#'    previous round's rendered Markdown, or its filled Markdown. Outputs are only compared with a rendered one: a
#'    file that still holds chunks or inline R code is taken as filled.
#' @param output_dir
#'    Folder to write the report to. Defaults to `round_dir`. If both are `NULL`, nothing is written.
#' @param csv_file,html_file
#'    File names for the report, inside `output_dir`. The CSV has one row per placeholder and stage, and each run is
#'    added to it, so it keeps a history. The HTML is a table of the latest run, and needs the `reactable` and
#'    `htmlwidgets` packages. Set either to `NULL` to skip it. Defaults to `"report.csv"` and `"report.html"`.
#'
#' @return The report, invisibly, as a data frame with one row per placeholder occurrence.
#' @examples
#' \dontrun{
#' validation_report(content, round_dir = "_rounds/report_20261217_103000")
#' }
#' @family checking
#' @export
validation_report <- function(
	code_content = list(),
	round_dir = NULL,
	returned = NULL,
	cleaned = NULL,
	filled = NULL,
	rendered = NULL,
	previous = NULL,
	output_dir = round_dir,
	csv_file = "report.csv",
	html_file = "report.html",
	placeholder_prefix = "placeholder_"
) {
	.check_code_content(code_content)

	# Step 1: find the stage files. Files given directly win, and the rest are looked for in the round folder.
	files <- list(previous = previous, returned = returned, cleaned = cleaned, filled = filled, rendered = rendered)
	previous_kind <- if (!is.null(previous)) .stage_kind(previous)
	rendered_note <- ""
	if (!is.null(round_dir)) {
		if (!dir.exists(round_dir)) {
			cli::cli_abort("Round folder not found: {.file {round_dir}}", class = "knittogether_error")
		}
		files$returned <- files$returned %||% .round_file(round_dir, "converted")
		files$cleaned <- files$cleaned %||% .round_file(round_dir, "cleaned")
		files$filled <- files$filled %||% .round_file(round_dir, "filled")
		files$rendered <- files$rendered %||% .round_file(round_dir, "rendered")
		# An HTML or PDF render never goes back to the writer, so it isn't checked. Say so, rather than leave the
		# column "not run" with no reason.
		if (is.null(files$rendered)) {
			# A .docx or .pptx that couldn't be converted has already had its own warning
			other <- list.files(round_dir, pattern = paste0("^", .round_files$rendered, "\\.(html?|pdf)$"))
			if (length(other)) {
				rendered_note <- sprintf("only a .docx or .pptx render is checked, not %s", paste(other, collapse = ", "))
			}
		}
		# The previous round is the base for spotting a missing or moved placeholder. Only a rendered document has
		# outputs to compare with, so its render is used if it has one, and otherwise its filled Markdown.
		previous_round <- if (is.null(files$previous)) .previous_round(round_dir)
		if (!is.null(previous_round)) {
			found <- list(rendered = .round_file(previous_round, "rendered"), filled = .round_file(previous_round, "filled"))
			found <- Filter(Negate(is.null), found)
			if (length(found)) {
				files$previous <- found[[1]]
				previous_kind <- names(found)[1]
			}
		}
	}

	# Step 2: read every stage with the same parser, so a placeholder can be followed from one stage to the next. A
	# stage with no file is NULL, and its column says "not run".
	read <- function(path) {
		if (is.null(path)) {
			return(NULL)
		}
		.check_file(path)
		.parse_stage(readLines(path, warn = FALSE), placeholder_prefix = placeholder_prefix, base_dir = dirname(path))
	}
	stages <- lapply(files, read)

	# Step 3: the code for each placeholder, and whether it changed since the last report. The last report is the CSV
	# about to be added to, or failing that the one in the previous round's folder.
	csv_path <- if (!is.null(output_dir) && !is.null(csv_file)) file.path(output_dir, basename(csv_file))
	previous_csv <- if (!is.null(files$previous)) file.path(dirname(files$previous), basename(csv_file %||% "report.csv"))
	code <- .code_table(code_content, previous_reports = c(csv_path, previous_csv))

	# Step 4: follow each placeholder through the stages
	report <- .build_report(stages, code, previous_kind, rendered_note)

	# Step 5: write it. The CSV is for keeping and comparing between rounds; the HTML is for reading.
	if (!is.null(output_dir)) {
		dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)
		if (!is.null(csv_file)) {
			.write_report_csv(report, csv_path)
		}
		if (!is.null(html_file)) {
			.write_report_html(report, file.path(output_dir, basename(html_file)))
		}
	}

	# One line in the console, so a run that went fine stays quiet and one that didn't says where to look
	counts <- table(factor(report$overall, levels = c("problem", "warn")))
	summary <- if (counts[["problem"]] > 0) {
		c("!" = "checked: {counts[['problem']]} with problems, {counts[['warn']]} to look at.")
	} else if (counts[["warn"]] > 0) {
		c("i" = "checked: {counts[['warn']]} to look at.")
	} else {
		c("v" = "checked, no problems.")
	}
	# Counted by placeholder, with its uses given too when one is used more than once. The counts after "checked" are
	# rows, so they're uses. paste0() drops a NULL, so with no output folder there is nothing to point to.
	n_placeholders <- length(unique(report$id))
	n_uses <- nrow(report)
	counted <- paste0("{n_placeholders} placeholder{?s}", if (n_uses > n_placeholders) " ({n_uses} uses)", " ")
	summary[] <- paste0(counted, summary, if (!is.null(output_dir)) " See {.file {output_dir}}.")
	cli::cli_inform(summary)

	invisible(report)
}

# Stages in the order they happen. "previous" is the comparison base, not a column of the report.
.report_stages <- c("returned", "cleaned", "filled", "rendered")

#' A stage's file in a round folder, or `NULL` (internal)
#'
#' Names in `.round_files` without an extension may be .md or .qmd, depending on `markdown_output_ext`. The
#' rendered document is kept as Word or PowerPoint, so it's converted to `05_rendered.md`, with its images in
#' `05_rendered_media/`, the first time it's checked and again whenever it's newer than that Markdown (a round
#' folder reused with `round_name` and rendered again). A conversion that fails is a warning, and the stage is left
#' out.
#' @noRd
.round_file <- function(dir, stage) {
	name <- .round_files[[stage]]
	if (nzchar(tools::file_ext(name))) {
		path <- file.path(dir, name)
		return(if (file.exists(path)) path)
	}
	hits <- list.files(dir, pattern = paste0("^", name, "\\.(md|qmd)$"), full.names = TRUE)
	office <- if (stage == "rendered") file.path(dir, paste0(name, c(".docx", ".pptx"))) else character()
	office <- office[file.exists(office)]
	# The Markdown is up to date unless the Word or PowerPoint file it was converted from has changed since
	up_to_date <- length(hits) && (!length(office) || file.mtime(hits[[1]]) >= max(file.mtime(office)))
	if (up_to_date) {
		return(hits[[1]])
	}
	if (!length(office)) {
		return(NULL)
	}

	# Convert the rendered Word or PowerPoint file
	md <- file.path(dir, paste0(name, ".md"))
	media <- file.path(dir, paste0(name, "_media"))
	# Absolute, so the image links Pandoc writes into the Markdown work from any folder. normalizePath() only makes a
	# folder that doesn't exist yet absolute on Windows.
	if (!.is_absolute_path(media)) {
		media <- file.path(normalizePath(getwd(), winslash = "/"), media)
	}
	media <- normalizePath(media, winslash = "/", mustWork = FALSE)
	tryCatch(
		{
			convert_markdown(office[[1]], markdown_file = md, media_base_dir = media)
			md
		},
		error = function(e) {
			cli::cli_warn(c(
				"!" = "Couldn't convert {.file {office[[1]]}}, so the rendered stage is left out of the report.",
				"i" = conditionMessage(e)
			))
			NULL
		}
	)
}

#' Whether a stage file is filled Markdown or a rendered document (internal)
#'
#' Filled Markdown still holds the code, as chunks (```` ```{r ````) or inline R (`` `r ``). A rendered document,
#' converted back to Markdown, holds only output. Outputs can only be compared with a rendered document.
#'
#' @return `"filled"` or `"rendered"`.
#' @noRd
.stage_kind <- function(path) {
	.check_file(path)
	text <- readLines(path, warn = FALSE)
	if (any(grepl("^ {0,3}(`{3,}|~{3,})\\s*\\{", text) | grepl("`r ", text, fixed = TRUE))) "filled" else "rendered"
}

#' The code for each placeholder in `code_content`, and whether it changed since the last report (internal)
#'
#' @param previous_reports CSV reports to read the last run's code hashes from, in order of preference. The first one
#'   that has them is used, and files that don't exist are skipped.
#' @return A data frame with `id`, `description`, `code`, `code_hash`, and `code_changed`: `TRUE` when the last report
#'   had a different hash for it.
#' @noRd
.code_table <- function(code_content, previous_reports = NULL) {
	rows <- lapply(names(code_content), function(id) {
		val <- code_content[[id]]
		if (inherits(val, "content_spec")) {
			code <- deparse1(val$content_expr, collapse = "\n", width.cutoff = 500L)
			desc <- val$description %||% NA_character_
		} else {
			code <- paste(as.character(val), collapse = " ")
			desc <- NA_character_
		}
		data.frame(id = id, description = as.character(desc), code = code, code_hash = rlang::hash(code))
	})
	empty <- data.frame(id = character(), description = character(), code = character(), code_hash = character())
	code <- do.call(rbind, c(list(empty), rows))

	# The CSV report keeps a row for every run, so only the latest run's hashes are compared with the code now
	last_hashes <- character()
	for (path in Filter(file.exists, previous_reports)) {
		log <- tryCatch(utils::read.csv(path, colClasses = "character"), error = function(e) NULL)
		if (is.null(log) || !all(c("time", "id", "stage", "code_hash") %in% names(log))) {
			next
		}
		log <- log[log$stage == "code" & nzchar(log$code_hash) & !is.na(log$id), , drop = FALSE]
		if (nrow(log)) {
			# Compared as times, not text: the text ends in the UTC offset, so around a change of clocks a later run
			# can sort first
			times <- as.POSIXct(log$time, format = "%Y-%m-%dT%H:%M:%OS%z", tz = "UTC")
			latest <- if (all(is.na(times))) log$time == max(log$time) else times %in% max(times, na.rm = TRUE)
			log <- log[latest, , drop = FALSE]
			log <- log[!duplicated(log$id), , drop = FALSE]
			last_hashes <- log$code_hash
			names(last_hashes) <- log$id
			break
		}
	}
	code$code_changed <- !is.na(last_hashes[code$id]) & last_hashes[code$id] != code$code_hash
	code
}

#' Words of a string, lower case (internal)
#' @noRd
.words <- function(x) {
	w <- strsplit(tolower(x %||% ""), "\\s+")[[1]]
	w[nzchar(w)]
}

#' How many words next to a placeholder are the same, counting outward from it (internal)
#'
#' @param before_a,after_a,before_b,after_b The text either side of the placeholder in two stages.
#' @return A list with `before` and `after`: the number of words that match, moving away from the placeholder, up
#'   to `k`.
#' @noRd
.adjacent_match <- function(before_a, after_a, before_b, after_b, k = 8L) {
	run <- function(x, y) {
		n <- min(length(x), length(y), k)
		i <- 0L
		while (i < n && identical(x[i + 1L], y[i + 1L])) {
			i <- i + 1L
		}
		i
	}
	list(before = run(rev(.words(before_a)), rev(.words(before_b))), after = run(.words(after_a), .words(after_b)))
}

#' Pair the occurrences of one placeholder in two stages, keeping their order (internal)
#'
#' An alignment that keeps order and pairs the occurrences whose context is most alike, so when the middle one of
#' three is deleted, the third still pairs with the third.
#'
#' How alike two contexts are is mostly the number of matching words right next to the placeholder, counted outward on
#' each side, because those are what tell two uses of the same placeholder apart. The words they share overall count
#' for a little, to break ties.
#'
#' @param a,b Data frames with `before` and `after` context of the occurrences in each stage, in document order.
#' @return An integer vector of length `nrow(b)`: the row of `a` each is paired with, or `NA`.
#' @noRd
.align <- function(a, b) {
	n <- nrow(a)
	m <- nrow(b)
	out <- rep(NA_integer_, m)
	if (!n || !m) {
		return(out)
	}
	k <- 8L
	similarity <- function(i, j) {
		adjacent <- .adjacent_match(a$before[i], a$after[i], b$before[j], b$after[j], k)
		words_a <- unique(c(.words(a$before[i]), .words(a$after[i])))
		words_b <- unique(c(.words(b$before[j]), .words(b$after[j])))
		all_words <- union(words_a, words_b)
		# Two empty contexts, such as two placeholders alone in a table cell, are alike
		shared <- if (length(all_words)) length(intersect(words_a, words_b)) / length(all_words) else 1
		(adjacent$before + adjacent$after) / (2 * k) + 0.1 * shared
	}
	sim <- outer(seq_len(n), seq_len(m), Vectorize(similarity))
	# score[i + 1, j + 1] is the best total for the first i of `a` and the first j of `b`. Each pair adds 1 plus how alike
	# it is, so as many as possible are paired, and the most alike of those.
	score <- matrix(0, n + 1L, m + 1L)
	for (i in seq_len(n)) {
		for (j in seq_len(m)) {
			pair <- score[i, j] + 1 + sim[i, j]
			score[i + 1L, j + 1L] <- max(pair, score[i, j + 1L], score[i + 1L, j])
		}
	}
	# Walk back from the end to read off the pairs that made the best total
	i <- n
	j <- m
	while (i > 0 && j > 0) {
		pair <- score[i, j] + 1 + sim[i, j]
		if (isTRUE(all.equal(score[i + 1L, j + 1L], pair))) {
			out[j] <- i
			i <- i - 1L
			j <- j - 1L
		} else if (score[i, j + 1L] >= score[i + 1L, j]) {
			i <- i - 1L
		} else {
			j <- j - 1L
		}
	}
	out
}

#' Build the report from the parsed stages (internal)
#'
#' @param stages Named list of `.parse_stage()` results (or `NULL`s): previous, returned, cleaned, filled, rendered.
#' @param code `.code_table()` result.
#' @param previous_kind `"rendered"` or `"filled"`: what the previous stage is, which decides whether outputs can be
#'   compared with it.
#' @param rendered_note Why the rendered stage wasn't checked, if there's a reason to give, or `""`.
#' @return A data frame with one row per placeholder occurrence.
#' @noRd
.build_report <- function(stages, code, previous_kind = NULL, rendered_note = "") {
	paired <- .pair_occurrences(stages, code$id)
	rows <- paired$rows
	stage_run <- function(stage) !is.null(stages[[stage]])
	context <- list(
		stage_run = stage_run,
		previous_kind = previous_kind,
		rendered_note = rendered_note,
		# With no draft blocks anywhere, the file was filled with draft_mode = FALSE, so nothing in it names the
		# placeholders that were filled
		filled_has_blocks = stage_run("filled") && any(!is.na(stages$filled$block)),
		ids_in_previous = rows$id[!is.na(paired$match$previous)]
	)

	out <- lapply(seq_len(nrow(rows)), function(r) {
		# The row's occurrence in each stage, read through `get()` and `has()` so the status rules needn't know how the
		# pairing is stored. A value from a stage the placeholder isn't in is NA.
		occ <- list(
			id = rows$id[r],
			get = function(stage, col) {
				k <- paired$match[[stage]][r]
				if (is.null(stages[[stage]]) || is.na(k)) NA else stages[[stage]][[col]][k]
			},
			has = function(stage) !is.null(stages[[stage]]) && !is.na(paired$match[[stage]][r]),
			# Other placeholders whose output in the previous round is this one's output now. Two charts swapped in Word
			# each look merely "changed" on their own; naming the other one says what actually happened.
			swapped_with = function(fingerprint) {
				previous <- paired$match$previous
				others <- which(!is.na(previous) & seq_along(previous) != r)
				unique(rows$id[others[stages$previous$fingerprint[previous[others]] %in% fingerprint]])
			}
		)
		.report_row(occ, code, context)
	})
	report <- do.call(rbind, c(list(.empty_report()), out))

	# Number repeats, and give each a label such as "total #2"
	report$occurrence <- .running_count(report$id)
	n_of <- table(report$id)
	repeated <- as.integer(n_of[report$id]) > 1L
	report$placeholder <- ifelse(repeated, paste0(report$id, " #", report$occurrence), report$id)

	rownames(report) <- NULL
	report
}

#' Pair each placeholder's occurrences across the stages (internal)
#'
#' Occurrences are paired stage by stage, in the order the stages happen, and one that pairs with nothing starts a new
#' row. Each row keeps the context it had in the latest stage it was found in, because that's what the next stage's
#' text will look most like. Placeholders with content but in no stage get a row too, so the report shows them.
#'
#' @return A list with `rows` (a data frame of `id`, `before`, `after`) and `match` (for each stage, the row of that
#'   stage's `.parse_stage()` result that each report row is paired with, or `NA`).
#' @noRd
.pair_occurrences <- function(stages, code_ids) {
	rows <- data.frame(id = character(), before = character(), after = character(), stringsAsFactors = FALSE)
	match <- list()
	new_row <- function(id) {
		rows[nrow(rows) + 1L, ] <<- list(id, "", "")
		match <<- lapply(match, function(m) c(m, NA_integer_))
		nrow(rows)
	}

	for (stage in c("previous", .report_stages)) {
		found <- stages[[stage]]
		match[[stage]] <- rep(NA_integer_, nrow(rows))
		if (is.null(found)) {
			next
		}
		for (id in unique(found$id)) {
			now <- which(found$id == id)
			earlier <- which(rows$id == id)
			context_now <- data.frame(
				before = found$context_before[now],
				after = found$context_after[now],
				stringsAsFactors = FALSE
			)
			pairs <- .align(rows[earlier, c("before", "after"), drop = FALSE], context_now)
			for (j in seq_along(now)) {
				r <- if (is.na(pairs[j])) new_row(id) else earlier[pairs[j]]
				match[[stage]][r] <- now[j]
				rows$before[r] <- context_now$before[j]
				rows$after[r] <- context_now$after[j]
			}
		}
	}
	for (id in setdiff(code_ids, rows$id)) {
		new_row(id)
	}
	list(rows = rows, match = match)
}

#' One row of the report (internal)
#' @noRd
.report_row <- function(occ, code, context) {
	id <- occ$id
	all_stages <- c("previous", .report_stages)
	code_row <- code[code$id == id, , drop = FALSE]
	defined <- nrow(code_row) > 0
	code_status <- if (!defined) {
		.status("problem", "no content defined: the placeholder will show as plain text")
	} else if (code_row$code_changed[1]) {
		.status("warn", "code changed since the last report")
	} else {
		.status("ok")
	}
	statuses <- list(
		code = code_status,
		returned = .status_returned(occ, context, in_doc = any(vapply(all_stages, occ$has, logical(1)))),
		cleaned = .status_cleaned(occ, context),
		filled = .status_filled(occ, context, defined),
		rendered = .status_rendered(occ, context)
	)
	status <- vapply(statuses, `[[`, "", "status")
	note <- vapply(statuses, `[[`, "", "note")

	# The context shown is from the earliest stage, which is what the writer was sent; context_now is only filled in
	# when the returned file differs, so an unchanged row stays quiet
	first_stage <- Find(occ$has, all_stages)
	context_then <- if (is.null(first_stage)) {
		c(NA, NA)
	} else {
		c(occ$get(first_stage, "context_before"), occ$get(first_stage, "context_after"))
	}
	context_now <- if (occ$has("returned")) {
		c(occ$get("returned", "context_before"), occ$get("returned", "context_after"))
	} else {
		context_then
	}
	fingerprint_now <- occ$get("rendered", "fingerprint")
	fingerprint_then <- occ$get("previous", "fingerprint")
	comparable <- identical(context$previous_kind, "rendered") && !is.na(fingerprint_now) && !is.na(fingerprint_then)
	# A plot's text is its image path, which tells the reader nothing, so its caption is shown instead
	image <- occ$get("rendered", "image")
	caption <- occ$get("rendered", "caption")
	value <- if (is.na(image)) {
		# A table's rules (----, ====, +---+) would fill the space shown and tell the reader nothing
		text <- trimws(gsub("\\s+", " ", gsub("[-=+:|]{3,}", " ", occ$get("rendered", "output_text"))))
		substr(text, 1L, 120L)
	} else {
		paste0("[image] ", if (is.na(caption)) basename(image) else caption)
	}
	# The heading from the latest stage, because the writer may have moved the placeholder to another section
	headings <- vapply(rev(all_stages), function(stage) as.character(occ$get(stage, "heading")), "", USE.NAMES = FALSE)
	location <- headings[!is.na(headings) & nzchar(headings)][1]

	data.frame(
		placeholder = id,
		id = id,
		occurrence = NA_integer_,
		# [1] gives NA for a placeholder with no content defined
		description = code_row$description[1],
		code = substr(code_row$code[1], 1L, 400L),
		code_hash = code_row$code_hash[1],
		code_status = status[["code"]],
		returned_status = status[["returned"]],
		cleaned_status = status[["cleaned"]],
		filled_status = status[["filled"]],
		rendered_status = status[["rendered"]],
		overall = if (any(status == "problem")) {
			"problem"
		} else if (any(status == "warn")) {
			"warn"
		} else {
			"ok"
		},
		value = value,
		output_changed = if (comparable) !identical(fingerprint_now, fingerprint_then) else NA,
		fingerprint = as.character(fingerprint_now),
		location = location,
		context_before = context_then[1],
		context_after = context_then[2],
		context_now = if (!identical(context_now, context_then)) {
			paste(context_now[1], "\u25ae", context_now[2])
		} else {
			NA_character_
		},
		notes = paste(paste0(names(note), ": ", note)[nzchar(note)], collapse = "; "),
		stringsAsFactors = FALSE
	)
}

# Helpers: the status of each stage ----

#' A stage's status and the note explaining it (internal)
#' @noRd
.status <- function(status, note = "") {
	list(status = status, note = note)
}

#' Do two fingerprints both exist and differ? (internal)
#'
#' A missing fingerprint (an image file that wasn't found, say) means "can't tell", not "changed".
#' @noRd
.fp_changed <- function(a, b) {
	!is.na(a) && !is.na(b) && !identical(a, b)
}

#' Returned: is the placeholder still in an intact draft block, where it was? (internal)
#' @noRd
.status_returned <- function(occ, context, in_doc) {
	if (!context$stage_run("returned")) {
		return(.status("not_run"))
	}
	if (!occ$has("returned")) {
		if (occ$has("previous")) {
			return(.status(
				"problem",
				sprintf(
					"missing: it was between \"%s\" and \"%s\"",
					occ$get("previous", "context_before"),
					occ$get("previous", "context_after")
				)
			))
		}
		if (!in_doc) {
			return(.status("problem", "content defined but the placeholder isn't in the document"))
		}
		return(.status("not_run"))
	}

	warns <- character()
	block_problem <- occ$get("returned", "problem")
	if (identical(occ$get("returned", "tracked"), "deleted")) {
		warns <- c(warns, "a tracked change deletes it")
	}
	if (occ$has("previous")) {
		warns <- c(warns, .changes_since_previous(occ, context$previous_kind))
	} else if (context$stage_run("previous") && occ$id %in% context$ids_in_previous) {
		warns <- c(warns, "an extra copy of this placeholder")
	}

	if (nzchar(block_problem)) {
		return(.status("problem", paste(c(paste("broken draft block:", block_problem), warns), collapse = "; ")))
	}
	if (length(warns)) {
		return(.status("warn", paste(warns, collapse = "; ")))
	}
	# A placeholder the writer has just typed is what the workflow expects, so it's noted rather than flagged
	if (!occ$has("previous") && context$stage_run("previous")) {
		return(.status("ok", "new placeholder"))
	}
	.status("ok")
}

#' What the writer changed about a placeholder since the previous round (internal)
#' @noRd
.changes_since_previous <- function(occ, previous_kind) {
	before_then <- occ$get("previous", "context_before")
	after_then <- occ$get("previous", "context_after")
	before_now <- occ$get("returned", "context_before")
	after_now <- occ$get("returned", "context_after")
	# A placeholder counts as moved when the word right next to it changed on both sides. Text edited on one side only
	# isn't a move: the report shows the new text around it, without a warning. A side with no text in either version (the
	# start or end of the document) hasn't changed.
	adjacent <- .adjacent_match(before_then, after_then, before_now, after_now, k = 1L)
	same_before <- adjacent$before > 0L || (!length(.words(before_then)) && !length(.words(before_now)))
	same_after <- adjacent$after > 0L || (!length(.words(after_then)) && !length(.words(after_now)))
	warns <- if (!same_before && !same_after) "moved: the text on both sides of it changed" else character()
	# Outputs can only be compared with a rendered document: a filled file holds code, not output
	if (!identical(previous_kind, "rendered")) {
		return(warns)
	}
	now <- occ$get("returned", "fingerprint")
	if (!.fp_changed(now, occ$get("previous", "fingerprint"))) {
		return(warns)
	}
	swapped <- occ$swapped_with(now)
	c(
		warns,
		if (length(swapped)) {
			paste0("output now matches what ", swapped, " showed: swapped?")
		} else {
			"output changed in Word (replaced or edited)"
		}
	)
}

#' Cleaned: is the placeholder back to bare, ready to fill? (internal)
#' @noRd
.status_cleaned <- function(occ, context) {
	if (!context$stage_run("cleaned")) {
		return(.status("not_run"))
	}
	if (!occ$has("cleaned")) {
		return(if (occ$has("returned")) .status("problem", "lost when clearing the draft") else .status("not_run"))
	}
	if (!is.na(occ$get("cleaned", "block"))) {
		return(.status("problem", "still in a draft block: not cleared"))
	}
	.status("ok")
}

#' Filled: was the placeholder replaced by its content? (internal)
#' @noRd
.status_filled <- function(occ, context, defined) {
	if (!context$stage_run("filled")) {
		return(.status("not_run"))
	}
	if (!occ$has("filled")) {
		if (!occ$has("cleaned")) {
			return(.status("not_run"))
		}
		# With draft_mode = FALSE the content takes the placeholder's place with nothing around it, so it can't be found
		if (!context$filled_has_blocks && defined) {
			return(.status("not_run", "no draft blocks to check (draft_mode = FALSE)"))
		}
		return(.status("warn", "not found after filling"))
	}
	if (is.na(occ$get("filled", "block"))) {
		return(.status("problem", if (defined) "not filled" else "not filled: no content defined"))
	}
	block_problem <- occ$get("filled", "problem")
	if (nzchar(block_problem)) {
		return(.status("problem", paste("broken draft block:", block_problem)))
	}
	.status("ok")
}

#' Rendered: did the placeholder produce output, without an R error? (internal)
#' @noRd
.status_rendered <- function(occ, context) {
	if (!context$stage_run("rendered")) {
		return(.status("not_run", context$rendered_note))
	}
	if (!occ$has("rendered")) {
		return(if (occ$has("filled")) .status("problem", "not in the rendered document") else .status("not_run"))
	}
	text <- occ$get("rendered", "output_text")
	if (is.na(occ$get("rendered", "block"))) {
		return(.status("problem", "no output: the placeholder shows as plain text"))
	}
	if (!nzchar(text) && is.na(occ$get("rendered", "image"))) {
		return(.status("problem", "the output is empty"))
	}
	# knitr writes an error into the output, after "## " when the chunk's output is shown as code
	if (grepl("(^|\\s)Error( in |:)", text)) {
		return(.status("problem", "the output contains an R error"))
	}
	changed <- identical(context$previous_kind, "rendered") &&
		occ$has("previous") &&
		.fp_changed(occ$get("rendered", "fingerprint"), occ$get("previous", "fingerprint"))
	if (changed) {
		return(.status("warn", "output changed since the last round"))
	}
	.status("ok")
}

#' The columns of the report, with no rows (internal)
#' @noRd
.empty_report <- function() {
	data.frame(
		placeholder = character(),
		id = character(),
		occurrence = integer(),
		description = character(),
		code = character(),
		code_hash = character(),
		code_status = character(),
		returned_status = character(),
		cleaned_status = character(),
		filled_status = character(),
		rendered_status = character(),
		overall = character(),
		value = character(),
		output_changed = logical(),
		fingerprint = character(),
		location = character(),
		context_before = character(),
		context_after = character(),
		context_now = character(),
		notes = character(),
		stringsAsFactors = FALSE
	)
}

#' Add a run of the report to the CSV, one row per placeholder and stage (internal)
#' @noRd
.write_report_csv <- function(report, path) {
	time <- format(Sys.time(), "%Y-%m-%dT%H:%M:%OS3%z")
	stage_cols <- c("code", .report_stages)
	long <- do.call(
		rbind,
		lapply(stage_cols, function(s) {
			data.frame(
				time = rep(time, nrow(report)),
				placeholder = report$placeholder,
				id = report$id,
				occurrence = report$occurrence,
				stage = rep(s, nrow(report)),
				status = report[[paste0(s, "_status")]],
				description = report$description,
				value = report$value,
				location = report$location,
				context_before = report$context_before,
				context_after = report$context_after,
				fingerprint = report$fingerprint,
				code_hash = if (s == "code") report$code_hash else rep(NA_character_, nrow(report)),
				notes = report$notes,
				stringsAsFactors = FALSE
			)
		})
	)
	long <- long[order(match(long$placeholder, report$placeholder), match(long$stage, stage_cols)), , drop = FALSE]

	if (file.exists(path)) {
		header <- tryCatch(names(utils::read.csv(path, nrows = 1L)), error = function(e) character())
		if (!identical(header, names(long))) {
			backup <- paste0(path, ".bak")
			file.rename(path, backup)
			cli::cli_warn("The existing report {.file {path}} has different columns, so it was moved to {.file {backup}}.")
		}
	}
	if (file.exists(path)) {
		utils::write.table(long, path, sep = ",", row.names = FALSE, col.names = FALSE, append = TRUE, qmethod = "double")
	} else {
		utils::write.csv(long, path, row.names = FALSE)
	}
	invisible(path)
}

#' The explanation above the HTML report: a summary, what the colours mean, and what each column is (internal)
#'
#' @param report The report data frame.
#' @param symbol,colour Named by status, as used for the table cells, so the key matches the table.
#' @return An htmltools tag list.
#' @noRd
.report_header <- function(report, symbol, colour) {
	tags <- htmltools::tags
	count <- function(status) sum(report$overall == status)
	summary_text <- sprintf(
		"%d placeholder use%s checked: %d need fixing, %d to look at, %d fine.",
		nrow(report),
		if (nrow(report) == 1L) "" else "s",
		count("problem"),
		count("warn"),
		count("ok")
	)
	key <- function(status, meaning) {
		tags$li(
			tags$span(
				style = paste0("display:inline-block;width:2em;text-align:center;background:", colour[[status]]),
				symbol[[status]]
			),
			" ",
			tags$b(status),
			": ",
			meaning
		)
	}
	term <- function(name, meaning) tags$li(tags$b(name), ": ", meaning)

	htmltools::tagList(
		tags$style("body { font-family: sans-serif; } .kt-report { max-width: 70em; margin: 1em 0; } .kt-report li { margin: .2em 0; }"),
		tags$div(
			class = "kt-report",
			tags$h2("Placeholder report"),
			tags$p(
				"Each row is one placeholder in the document. The coloured columns show whether it came through each ",
				"stage of the round, from the code that fills it to the rendered document."
			),
			tags$p(tags$b(summary_text)),
			tags$details(
				open = NA,
				tags$summary(tags$b("What the colours mean")),
				tags$ul(
					key("ok", "nothing to do. A note may still say something, such as that the writer added this placeholder."),
					key("warn", "worth a look, for example it moved, was copied, or its output changed in Word. The Notes column says why."),
					key("problem", "needs fixing, for example it's missing, its draft block is broken, or it has no content defined."),
					key("not_run", "that stage wasn't run, so there was nothing to check. The rendered stage is only checked if you gave render to run_workflow() and the output is Word or PowerPoint.")
				)
			),
			tags$details(
				open = NA,
				tags$summary(tags$b("The stages, left to right")),
				tags$ul(
					term("Code", "the placeholder has content defined in your R code. Flagged if that code changed since the last report."),
					term("Returned", "the writer's file still has the placeholder in an intact draft block, where it was last round."),
					term("Cleaned", "the draft block was turned back into a bare placeholder, ready to fill."),
					term("Filled", "the placeholder was replaced with its R content."),
					term("Rendered", "the rendered document has output for it, with no R error.")
				)
			),
			tags$details(
				open = NA,
				tags$summary(tags$b("The other columns")),
				tags$ul(
					term("Placeholder", "the placeholder as the writer typed it. A number after it, such as #2, is the second use of the same placeholder."),
					term("Description", "what you said the content is, in define_content()."),
					term("Output", "what the placeholder shows in the rendered document, if there is one."),
					term("Location", "the heading the placeholder sits under."),
					term("Context", "the text either side of it last round. The black box marks the placeholder's position."),
					term("Context now", "the text around it in the writer's file. Only shown when it differs from Context, so you can see what they changed."),
					term("Notes", "why a stage isn't ok, or anything else worth knowing."),
					term("Code", "the R code that fills the placeholder.")
				)
			)
		)
	)
}

#' Write the report as an HTML table (internal)
#'
#' Uses reactable and saves the widget with htmlwidgets, which takes about a second. Rendering a Quarto page for it
#' took far longer, and every run of run_workflow() makes a report. If the packages are missing, or the page can't be
#' saved, it's a warning: the CSV has already been written.
#' @noRd
.write_report_html <- function(report, path) {
	if (!rlang::is_installed(c("reactable", "htmlwidgets"))) {
		cli::cli_warn("Skipping the HTML report: it needs the {.pkg reactable} and {.pkg htmlwidgets} packages.")
		return(invisible(NULL))
	}
	symbol <- c(ok = "\u2713", warn = "\u26a0", problem = "\u2717", not_run = "\u2013")
	colour <- c(ok = "#e6f4ea", warn = "#fff4e0", problem = "#fde7e9", not_run = "#f2f2f2")
	stage_names <- c(code = "Code", returned = "Returned", cleaned = "Cleaned", filled = "Filled", rendered = "Rendered")

	shown <- report[, c(
		"placeholder",
		"description",
		paste0(names(stage_names), "_status"),
		"value",
		"location",
		"context_before",
		"context_after",
		"context_now",
		"notes",
		"code"
	)]
	shown$context <- ifelse(
		is.na(shown$context_before) & is.na(shown$context_after),
		NA_character_,
		paste(shown$context_before, "\u25ae", shown$context_after)
	)
	shown$context_before <- NULL
	shown$context_after <- NULL
	shown <- shown[, c(
		"placeholder",
		"description",
		paste0(names(stage_names), "_status"),
		"value",
		"location",
		"context",
		"context_now",
		"notes",
		"code"
	)]

	status_col <- function(name) {
		reactable::colDef(
			name = name,
			align = "center",
			maxWidth = 90,
			cell = function(value) symbol[[value]],
			style = function(value) list(background = colour[[value]])
		)
	}
	status_cols <- lapply(stage_names, status_col)
	names(status_cols) <- paste0(names(stage_names), "_status")
	columns <- c(
		list(
			placeholder = reactable::colDef(name = "Placeholder", minWidth = 140),
			description = reactable::colDef(name = "Description", minWidth = 160),
			value = reactable::colDef(name = "Output", minWidth = 140),
			location = reactable::colDef(name = "Location", minWidth = 140),
			context = reactable::colDef(name = "Context", minWidth = 220),
			context_now = reactable::colDef(name = "Context now", minWidth = 220),
			notes = reactable::colDef(name = "Notes", minWidth = 260),
			code = reactable::colDef(
				name = "Code",
				minWidth = 200,
				style = list(fontFamily = "monospace", whiteSpace = "pre-wrap")
			)
		),
		status_cols
	)

	widget <- reactable::reactable(
		shown,
		columns = columns,
		columnGroups = list(reactable::colGroup(
			name = "What happened at each stage",
			columns = paste0(names(stage_names), "_status")
		)),
		filterable = TRUE,
		searchable = TRUE,
		defaultPageSize = 50,
		wrap = TRUE,
		compact = TRUE
	)
	widget <- htmlwidgets::prependContent(widget, .report_header(report, symbol, colour))

	file <- normalizePath(path, mustWork = FALSE)
	save <- function(selfcontained) {
		htmlwidgets::saveWidget(widget, file, selfcontained = selfcontained, title = "Placeholder report")
	}
	tryCatch(
		# One self-contained file is easiest to share, but it needs Pandoc. Without Pandoc, the page's scripts go in a
		# folder beside it instead.
		tryCatch(save(TRUE), error = function(e) save(FALSE)),
		error = function(e) {
			cli::cli_warn(c(
				"!" = "The HTML report could not be written. The CSV was still written.",
				"i" = conditionMessage(e)
			))
		}
	)
	invisible(path)
}
