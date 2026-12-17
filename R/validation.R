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
#' * **Rendered**: the rendered document has output for it, with no R error.
#'
#' Each stage is marked `ok`, `warn` (worth a look: moved, copied, output changed, a tracked change deletes it),
#' `problem` (missing, a broken draft block, no content defined, not filled) or `not_run` (no file for that stage).
#'
#' The previous round is used to tell whether a placeholder is missing or moved: its rendered document if there is
#' one, otherwise its filled Markdown. Whether an output changed is told from a fingerprint: the image file for a
#' plot, the text for anything else. Image files can change when the plot looks the same (on another computer, or
#' when Word compresses pictures), so a changed output is only ever a `warn`.
#'
#' @section Placeholders used more than once:
#' Each use of a placeholder is a row of its own (column `occurrence`). Uses are matched with the same use in the
#' previous round by the words right next to them (up to eight on each side), keeping their order, rather than by
#' their position alone. So if the writer deletes the second of three, it's the second that is reported missing,
#' with the text it used to sit between, and the other two are `ok`.
#'
#' A use counts as moved only when the word right next to it changed on both sides. An edit elsewhere in the
#' sentence isn't flagged, but the new text around it is shown in `context_now`.
#'
#' Two uses with the same words around them (the same phrase in two table cells, say) can't be told apart, and are
#' matched in order. The same goes when the text around them was rewritten as well. The number reported missing is
#' then right, but the row may point at the wrong use.
#'
#' @section Columns:
#' `placeholder`, `id` and `occurrence` say which use the row is about; `description` and `code` come from
#' `code_content`; `code_status` to `rendered_status` are the stages above, and `overall` the worst of them;
#' `value` is its output in the rendered document (empty if there's no rendered stage); `fingerprint` is that
#' output's fingerprint and `output_changed` whether it differs from the previous round's rendered document;
#' `location` is the heading it sits under; `context_before` and `context_after` are the text either side of it in
#' the previous round (or the earliest stage there is), and `context_now` the text around it in the writer's file,
#' given only when that's different; `notes` says why a stage isn't `ok`.
#'
#' @inheritParams replace_placeholders
#' @param code_content
#'    The content for each placeholder, as made by [placeholder_map()].
#' @param round_dir
#'    A round folder made by [run_workflow()]. Any stage file not given is taken from it, and the previous round is
#'    found next to it. If the folder has a rendered `.docx` or `.pptx` but no `05_rendered.md`, it is converted
#'    first. Defaults to `NULL`.
#' @param returned,cleaned,filled,rendered,previous
#'    Paths to the Markdown of each stage, to use instead of (or without) a round folder. `previous` is the
#'    rendered (or filled) Markdown of the previous round.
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
	placeholder_prefix = "placeholder_",
	draft_mode_prefix = "DRAFT_CONTENT_START",
	draft_mode_suffix = "DRAFT_CONTENT_END"
) {
	if (!is.list(code_content) || (length(code_content) && is.null(names(code_content)))) {
		cli::cli_abort(
			"{.arg code_content} must be a named list, as made by {.fn placeholder_map}.",
			class = "knittogether_error"
		)
	}

	files <- .report_files(round_dir, returned, cleaned, filled, rendered, previous)
	read <- function(path) {
		if (is.null(path)) {
			return(NULL)
		}
		if (!file.exists(path)) {
			cli::cli_abort("File not found: {.file {path}}", class = "knittogether_error")
		}
		.parse_stage(
			readLines(path, warn = FALSE),
			placeholder_prefix = placeholder_prefix,
			draft_mode_prefix = draft_mode_prefix,
			draft_mode_suffix = draft_mode_suffix,
			base_dir = dirname(path)
		)
	}
	stages <- lapply(files, read)

	code <- .code_table(code_content)
	csv_path <- if (!is.null(output_dir) && !is.null(csv_file)) file.path(output_dir, basename(csv_file))
	prev_csv <- if (!is.null(files$previous)) file.path(dirname(files$previous), basename(csv_file %||% "report.csv"))
	prev_hash <- .previous_code_hashes(c(csv_path, prev_csv))

	report <- .build_report(stages, code, prev_hash, previous_kind = attr(files, "previous_kind"))

	if (!is.null(output_dir)) {
		dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)
		if (!is.null(csv_file)) {
			.write_report_csv(report, csv_path)
		}
		if (!is.null(html_file)) {
			.write_report_html(report, file.path(output_dir, basename(html_file)))
		}
	}

	counts <- table(factor(report$overall, levels = c("problem", "warn")))
	where <- if (!is.null(output_dir)) " See {.file {output_dir}}." else ""
	if (counts[["problem"]] > 0) {
		cli::cli_inform(c("!" = paste0(
			"{nrow(report)} placeholder{?s} checked: {counts[['problem']]} with problems, {counts[['warn']]} to look at.",
			where
		)))
	} else if (counts[["warn"]] > 0) {
		cli::cli_inform(c("i" = paste0("{nrow(report)} placeholder{?s} checked: {counts[['warn']]} to look at.", where)))
	} else {
		cli::cli_inform(c("v" = paste0("{nrow(report)} placeholder{?s} checked, no problems.", where)))
	}

	invisible(report)
}

# Stages in the order they happen. "previous" is the comparison base, not a column of the report.
.report_stages <- c("returned", "cleaned", "filled", "rendered")

#' Find the stage files for a report (internal)
#'
#' Files given directly win; the rest are looked for in the round folder. A rendered .docx or .pptx with no Markdown
#' is converted. The previous round's rendered Markdown is preferred, then its filled Markdown.
#'
#' @return A named list of paths (or `NULL`s), with attribute `previous_kind`: `"rendered"`, `"filled"` or `NULL`.
#' @noRd
.report_files <- function(round_dir, returned, cleaned, filled, rendered, previous) {
	files <- list(previous = previous, returned = returned, cleaned = cleaned, filled = filled, rendered = rendered)
	previous_kind <- if (!is.null(previous)) "rendered"

	if (!is.null(round_dir)) {
		if (!dir.exists(round_dir)) {
			cli::cli_abort("Round folder not found: {.file {round_dir}}", class = "knittogether_error")
		}
		in_round <- function(dir, stage) {
			name <- .round_files[[stage]]
			if (nzchar(tools::file_ext(name))) {
				p <- file.path(dir, name)
				return(if (file.exists(p)) p)
			}
			hits <- list.files(dir, pattern = paste0("^", name, "\\.(md|qmd)$"), full.names = TRUE)
			if (length(hits)) hits[[1]]
		}
		files$returned <- files$returned %||% in_round(round_dir, "converted")
		files$cleaned <- files$cleaned %||% in_round(round_dir, "cleaned")
		files$filled <- files$filled %||% in_round(round_dir, "filled")
		files$rendered <- files$rendered %||% .rendered_markdown(round_dir)

		if (is.null(files$previous)) {
			prev <- .previous_round(round_dir)
			if (!is.null(prev)) {
				files$previous <- .rendered_markdown(prev)
				previous_kind <- if (!is.null(files$previous)) "rendered"
				if (is.null(files$previous)) {
					files$previous <- in_round(prev, "filled")
					previous_kind <- if (!is.null(files$previous)) "filled"
				}
			}
		}
	}
	attr(files, "previous_kind") <- previous_kind
	files
}

#' The rendered document of a round, as Markdown (internal)
#'
#' Uses `05_rendered.md` if it exists, otherwise converts `05_rendered.docx` or `.pptx` into it, with its images in
#' `05_rendered_media/`. A conversion that fails is a warning, and the stage is skipped.
#'
#' @return The path to the Markdown, or `NULL`.
#' @noRd
.rendered_markdown <- function(round_dir) {
	md <- file.path(round_dir, paste0(.round_files$rendered, ".md"))
	if (file.exists(md)) {
		return(md)
	}
	office <- file.path(round_dir, paste0(.round_files$rendered, c(".docx", ".pptx")))
	office <- office[file.exists(office)]
	if (!length(office)) {
		return(NULL)
	}
	media <- normalizePath(file.path(round_dir, paste0(.round_files$rendered, "_media")), winslash = "/", mustWork = FALSE)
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

#' Description, code preview and code hash for each placeholder in `code_content` (internal)
#' @noRd
.code_table <- function(code_content) {
	ids <- names(code_content)
	if (!length(ids)) {
		return(data.frame(id = character(), description = character(), code = character(), code_hash = character()))
	}
	rows <- lapply(ids, function(id) {
		val <- code_content[[id]]
		if (.is_content_spec(val) || (is.list(val) && !is.null(val$content_expr))) {
			code <- if (is.null(val$content_expr)) "" else paste(.deparse1(val$content_expr), collapse = "\n")
			desc <- val$description %||% NA_character_
		} else {
			code <- paste(as.character(val), collapse = " ")
			desc <- NA_character_
		}
		data.frame(
			id = id,
			description = as.character(desc),
			code = code,
			code_hash = rlang::hash(code),
			stringsAsFactors = FALSE
		)
	})
	do.call(rbind, rows)
}

#' The code hash of each placeholder in the latest run of earlier reports (internal)
#'
#' @param paths CSV reports to look in, in order of preference. Missing files are skipped.
#' @return A named character vector: code hash by placeholder ID.
#' @noRd
.previous_code_hashes <- function(paths) {
	for (path in paths) {
		if (is.null(path) || !file.exists(path)) {
			next
		}
		log <- tryCatch(
			utils::read.csv(path, stringsAsFactors = FALSE, colClasses = "character"),
			error = function(e) NULL
		)
		if (is.null(log) || !all(c("time", "id", "stage", "code_hash") %in% names(log))) {
			next
		}
		log <- log[log$stage == "code" & nzchar(log$code_hash) & !is.na(log$id), , drop = FALSE]
		if (!nrow(log)) {
			next
		}
		log <- log[log$time == max(log$time), , drop = FALSE]
		log <- log[!duplicated(log$id), , drop = FALSE]
		hashes <- log$code_hash
		names(hashes) <- log$id
		return(hashes)
	}
	character()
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
		while (i < n && identical(x[i + 1L], y[i + 1L])) i <- i + 1L
		i
	}
	list(
		before = run(rev(.words(before_a)), rev(.words(before_b))),
		after = run(.words(after_a), .words(after_b))
	)
}

#' How alike the surroundings of two occurrences are, from 0 to about 1 (internal)
#'
#' Mostly the words right next to the placeholder, counted outward on each side, because those tell two occurrences
#' of the same placeholder apart; the overlap of all the words breaks ties.
#'
#' @param a,b Lists with `before` and `after`.
#' @noRd
.context_similarity <- function(a, b, k = 8L) {
	adj <- .adjacent_match(a$before, a$after, b$before, b$after, k)
	wa <- unique(c(.words(a$before), .words(a$after)))
	wb <- unique(c(.words(b$before), .words(b$after)))
	overlap <- if (!length(wa) && !length(wb)) 1 else length(intersect(wa, wb)) / length(union(wa, wb))
	(adj$before + adj$after) / (2 * k) + 0.1 * overlap
}

#' Has a placeholder moved? The words right next to it changed on both sides (internal)
#'
#' Text edited on one side only isn't counted: the report shows the new context, without a warning.
#' @noRd
.moved <- function(before_then, after_then, before_now, after_now) {
	adj <- .adjacent_match(before_then, after_then, before_now, after_now, k = 1L)
	# A side with no text in either version (the start or end of the document) hasn't changed
	same_before <- adj$before > 0L || (!length(.words(before_then)) && !length(.words(before_now)))
	same_after <- adj$after > 0L || (!length(.words(after_then)) && !length(.words(after_now)))
	!same_before && !same_after
}

#' Pair the occurrences of one placeholder in two stages, keeping their order (internal)
#'
#' An alignment that keeps order and pairs the occurrences whose context is most alike, so when the middle one of
#' three is deleted, the third still pairs with the third.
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
	sim <- matrix(0, n, m)
	for (i in seq_len(n)) {
		for (j in seq_len(m)) {
			sim[i, j] <- .context_similarity(a[i, ], b[j, ])
		}
	}
	score <- matrix(0, n + 1L, m + 1L)
	for (i in seq_len(n)) {
		for (j in seq_len(m)) {
			pair <- score[i, j] + 1 + sim[i, j]
			score[i + 1L, j + 1L] <- max(pair, score[i, j + 1L], score[i + 1L, j])
		}
	}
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
#' @param prev_hash Code hashes from the last report.
#' @param previous_kind `"rendered"` or `"filled"`: what the previous stage is, which decides whether outputs can be
#'   compared with it.
#' @return A data frame with one row per placeholder occurrence.
#' @noRd
.build_report <- function(stages, code, prev_hash = character(), previous_kind = NULL) {
	# The rows: occurrences are paired stage by stage, and an occurrence that pairs with nothing starts a new row.
	# Each row keeps the context it had in the latest stage it was found in, to pair it with the next stage.
	rows <- data.frame(id = character(), before = character(), after = character(), stringsAsFactors = FALSE)
	match <- list()
	order_stages <- c("previous", .report_stages)
	for (s in order_stages) {
		df <- stages[[s]]
		match[[s]] <- rep(NA_integer_, nrow(rows))
		if (is.null(df)) {
			next
		}
		tokens <- which(!is.na(df$token))
		for (id in unique(df$id[tokens])) {
			b <- tokens[df$id[tokens] == id]
			a <- which(rows$id == id)
			ctx_b <- data.frame(before = df$context_before[b], after = df$context_after[b], stringsAsFactors = FALSE)
			paired <- .align(rows[a, c("before", "after"), drop = FALSE], ctx_b)
			for (j in seq_along(b)) {
				if (!is.na(paired[j])) {
					r <- a[paired[j]]
				} else {
					rows[nrow(rows) + 1L, ] <- list(id, "", "")
					for (s2 in names(match)) {
						match[[s2]] <- c(match[[s2]], NA_integer_)
					}
					r <- nrow(rows)
				}
				match[[s]][r] <- b[j]
				rows$before[r] <- ctx_b$before[j]
				rows$after[r] <- ctx_b$after[j]
			}
		}
	}

	# Placeholders with content but in no stage, so the report shows them
	for (id in setdiff(code$id, rows$id)) {
		rows[nrow(rows) + 1L, ] <- list(id, "", "")
		for (s in names(match)) {
			match[[s]] <- c(match[[s]], NA_integer_)
		}
	}

	get <- function(s, r, col) {
		k <- match[[s]][r]
		if (is.null(stages[[s]]) || is.na(k)) NA else stages[[s]][[col]][k]
	}
	has <- function(s, r) !is.null(stages[[s]]) && !is.na(match[[s]][r])
	stage_run <- function(s) !is.null(stages[[s]])
	filled_has_markers <- stage_run("filled") && nrow(stages$filled) > 0

	out <- lapply(seq_len(nrow(rows)), function(r) {
		id <- rows$id[r]
		defined <- id %in% code$id
		in_doc <- any(vapply(c("previous", .report_stages), function(s) has(s, r), logical(1)))
		status <- list()
		note <- list()
		set <- function(s, st, n = "") {
			status[[s]] <<- st
			note[[s]] <<- n
		}

		# Code
		if (!defined) {
			set("code", "problem", "no content defined: the placeholder will show as plain text")
		} else {
			h <- code$code_hash[code$id == id]
			if (!is.na(prev_hash[id]) && !identical(unname(prev_hash[id]), h)) {
				set("code", "warn", "code changed since the last report")
			} else {
				set("code", "ok")
			}
		}

		# Returned
		if (!stage_run("returned")) {
			set("returned", "not_run")
		} else if (!has("returned", r)) {
			if (has("previous", r)) {
				set("returned", "problem", sprintf(
					"missing: it was between \"%s\" and \"%s\"",
					get("previous", r, "context_before"),
					get("previous", r, "context_after")
				))
			} else if (!in_doc) {
				set("returned", "problem", "content defined but the placeholder isn't in the document")
			} else {
				set("returned", "not_run")
			}
		} else {
			problems <- character()
			warns <- character()
			p <- get("returned", r, "problem")
			if (nzchar(p)) problems <- c(problems, paste("broken draft block:", p))
			if (identical(get("returned", r, "tracked"), "deleted")) warns <- c(warns, "a tracked change deletes it")
			if (isFALSE(get("returned", r, "marker_first"))) warns <- c(warns, "the marker isn't at the start of its block")
			if (has("previous", r)) {
				if (.moved(
					get("previous", r, "context_before"), get("previous", r, "context_after"),
					get("returned", r, "context_before"), get("returned", r, "context_after")
				)) {
					warns <- c(warns, "moved: the text on both sides of it changed")
				}
				if (identical(previous_kind, "rendered")) {
					now <- get("returned", r, "fingerprint")
					then <- get("previous", r, "fingerprint")
					if (!is.na(now) && !is.na(then) && !identical(now, then)) {
						swapped <- .swapped_with(now, r, "previous", match, stages, rows)
						warns <- c(warns, if (length(swapped)) {
							paste0("output now matches what ", swapped, " showed: swapped?")
						} else {
							"output changed in Word (replaced or edited)"
						})
					}
				}
			} else if (!is.null(stages$previous)) {
				if (id %in% rows$id[!is.na(match$previous)]) {
					warns <- c(warns, "an extra copy of this placeholder")
				} else {
					warns <- c(warns, "new placeholder")
				}
			}
			if (length(problems)) {
				set("returned", "problem", paste(c(problems, warns), collapse = "; "))
			} else if (length(warns)) {
				set("returned", "warn", paste(warns, collapse = "; "))
			} else {
				set("returned", "ok")
			}
		}

		# Cleaned
		if (!stage_run("cleaned")) {
			set("cleaned", "not_run")
		} else if (!has("cleaned", r)) {
			set("cleaned", if (has("returned", r)) "problem" else "not_run", if (has("returned", r)) "lost when clearing the draft" else "")
		} else if (!is.na(get("cleaned", r, "block"))) {
			set("cleaned", "problem", "still in a draft block: not cleared")
		} else {
			set("cleaned", "ok")
		}

		# Filled
		if (!stage_run("filled")) {
			set("filled", "not_run")
		} else if (!filled_has_markers) {
			set("filled", "not_run", "no markers to check (draft_mode = FALSE and marker_mode = \"off\")")
		} else if (!has("filled", r)) {
			set("filled", if (has("cleaned", r)) "warn" else "not_run", if (has("cleaned", r)) "no marker after filling" else "")
		} else if (is.na(get("filled", r, "block"))) {
			if (!defined) {
				set("filled", "problem", "not filled: no content defined")
			} else if (draft_blocks_in(stages$filled)) {
				set("filled", "problem", "not filled")
			} else {
				set("filled", "ok", "filled (no draft block)")
			}
		} else if (nzchar(get("filled", r, "problem"))) {
			set("filled", "problem", paste("broken draft block:", get("filled", r, "problem")))
		} else {
			set("filled", "ok")
		}

		# Rendered
		if (!stage_run("rendered")) {
			set("rendered", "not_run")
		} else if (!has("rendered", r)) {
			set("rendered", if (has("filled", r)) "problem" else "not_run", if (has("filled", r)) "not in the rendered document" else "")
		} else {
			text <- get("rendered", r, "output_text")
			img <- get("rendered", r, "image")
			if (is.na(get("rendered", r, "block"))) {
				set("rendered", "problem", "no output: the placeholder shows as plain text")
			} else if (!nzchar(text) && is.na(img)) {
				set("rendered", "problem", "the output is empty")
			} else if (grepl("(^|\\s)(## )?Error( in |:)", text)) {
				set("rendered", "problem", "the output contains an R error")
			} else if (identical(previous_kind, "rendered") && has("previous", r) &&
				!is.na(get("rendered", r, "fingerprint")) && !is.na(get("previous", r, "fingerprint")) &&
				!identical(get("rendered", r, "fingerprint"), get("previous", r, "fingerprint"))) {
				set("rendered", "warn", "output changed since the last round")
			} else {
				set("rendered", "ok")
			}
		}

		latest <- function(col) {
			for (s in rev(c("previous", .report_stages))) {
				v <- get(s, r, col)
				if (!is.na(v) && !identical(v, "")) {
					return(v)
				}
			}
			NA_character_
		}
		first <- function(col) {
			for (s in c("previous", .report_stages)) {
				if (has(s, r)) return(get(s, r, col))
			}
			NA_character_
		}
		value <- if (has("rendered", r)) {
			img <- get("rendered", r, "image")
			txt <- get("rendered", r, "output_text")
			if (!is.na(img)) {
				cap <- get("rendered", r, "caption")
				paste0("[image] ", if (!is.na(cap)) cap else basename(img))
			} else {
				substr(txt, 1L, 120L)
			}
		} else {
			NA_character_
		}
		ctx_then <- c(first("context_before"), first("context_after"))
		ctx_now <- if (has("returned", r)) c(get("returned", r, "context_before"), get("returned", r, "context_after")) else ctx_then
		fp_now <- get("rendered", r, "fingerprint")
		fp_then <- get("previous", r, "fingerprint")

		statuses <- unlist(status)
		data.frame(
			placeholder = id,
			id = id,
			occurrence = NA_integer_,
			description = if (defined) code$description[code$id == id] else NA_character_,
			code = if (defined) substr(code$code[code$id == id], 1L, 400L) else NA_character_,
			code_hash = if (defined) code$code_hash[code$id == id] else NA_character_,
			code_status = status$code,
			returned_status = status$returned,
			cleaned_status = status$cleaned,
			filled_status = status$filled,
			rendered_status = status$rendered,
			overall = if (any(statuses == "problem")) "problem" else if (any(statuses == "warn")) "warn" else "ok",
			value = value,
			output_changed = if (identical(previous_kind, "rendered") && !is.na(fp_now) && !is.na(fp_then)) !identical(fp_now, fp_then) else NA,
			fingerprint = if (!is.na(fp_now)) fp_now else NA_character_,
			location = latest("heading"),
			context_before = ctx_then[1],
			context_after = ctx_then[2],
			context_now = if (!identical(ctx_now, ctx_then)) paste(ctx_now[1], "\u25ae", ctx_now[2]) else NA_character_,
			notes = paste(
				unlist(Map(function(s, n) if (nzchar(n)) paste0(s, ": ", n), names(note), note)),
				collapse = "; "
			),
			stringsAsFactors = FALSE
		)
	})

	report <- do.call(rbind, c(list(.empty_report()), out))

	# Number repeats, and give each a label such as "total #2"
	report$occurrence <- vapply(
		seq_len(nrow(report)),
		function(i) sum(report$id[seq_len(i)] == report$id[i]),
		integer(1)
	)
	n_of <- table(report$id)
	repeated <- as.integer(n_of[report$id]) > 1L
	report$placeholder <- ifelse(repeated, paste0(report$id, " #", report$occurrence), report$id)

	# Draft blocks with no placeholder, and stray end markers, in the returned file
	report <- rbind(report, .orphan_rows(stages$returned, "returned"))
	rownames(report) <- NULL
	report
}

#' Does a stage have any draft blocks? (internal)
#' @noRd
draft_blocks_in <- function(df) any(!is.na(df$block))

#' Which other placeholder showed this output in the previous stage (internal)
#' @noRd
.swapped_with <- function(fingerprint, r, base, match, stages, rows) {
	df <- stages[[base]]
	if (is.null(df)) {
		return(character())
	}
	others <- which(!is.na(match[[base]]) & seq_along(match[[base]]) != r)
	hits <- others[df$fingerprint[match[[base]][others]] %in% fingerprint]
	unique(rows$id[hits])
}

#' Rows for draft blocks with no placeholder and stray end markers in a stage (internal)
#' @noRd
.orphan_rows <- function(df, stage) {
	if (is.null(df)) {
		return(.empty_report())
	}
	orphans <- df[is.na(df$token), , drop = FALSE]
	if (!nrow(orphans)) {
		return(.empty_report())
	}
	rows <- lapply(seq_len(nrow(orphans)), function(i) {
		o <- orphans[i, ]
		what <- if (identical(o$problem, "end-without-start")) "end marker with no start" else "draft block with no placeholder"
		r <- .empty_report()[NA_integer_, ]
		r$placeholder <- paste0("(", what, ", line ", o$line, ")")
		r$code_status <- "not_run"
		r[paste0(.report_stages, "_status")] <- "not_run"
		r[[paste0(stage, "_status")]] <- "problem"
		r$overall <- "problem"
		r$value <- substr(o$output_text, 1L, 120L)
		r$location <- o$heading
		r$context_before <- o$context_before
		r$context_after <- o$context_after
		r$notes <- paste0(
			stage, ": ", what,
			if (identical(what, "draft block with no placeholder")) ": its marker was deleted, so it can't be refilled" else ""
		)
		r
	})
	do.call(rbind, rows)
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
	long <- do.call(rbind, lapply(stage_cols, function(s) {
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
	}))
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
		"placeholder", "description", paste0(names(stage_names), "_status"), "value", "location",
		"context_before", "context_after", "context_now", "notes", "code"
	)]
	shown$context <- ifelse(
		is.na(shown$context_before) & is.na(shown$context_after),
		NA_character_,
		paste(shown$context_before, "\u25ae", shown$context_after)
	)
	shown$context_before <- NULL
	shown$context_after <- NULL
	shown <- shown[, c(
		"placeholder", "description", paste0(names(stage_names), "_status"), "value", "location", "context",
		"context_now", "notes", "code"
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
			value = reactable::colDef(name = "Rendered", minWidth = 140),
			location = reactable::colDef(name = "Location", minWidth = 140),
			context = reactable::colDef(name = "Context", minWidth = 220),
			context_now = reactable::colDef(name = "Context now", minWidth = 220),
			notes = reactable::colDef(name = "Notes", minWidth = 260),
			code = reactable::colDef(name = "Code", minWidth = 200, style = list(fontFamily = "monospace", whiteSpace = "pre-wrap"))
		),
		status_cols
	)

	widget <- reactable::reactable(
		shown,
		columns = columns,
		filterable = TRUE,
		searchable = TRUE,
		defaultPageSize = 50,
		wrap = TRUE,
		compact = TRUE
	)

	tryCatch(
		{
			selfcontained <- rmarkdown_pandoc_available()
			htmlwidgets::saveWidget(widget, normalizePath(path, mustWork = FALSE), selfcontained = selfcontained, title = "Placeholder report")
			lib <- file.path(dirname(path), paste0(tools::file_path_sans_ext(basename(path)), "_files"))
			if (selfcontained && dir.exists(lib)) unlink(lib, recursive = TRUE)
		},
		error = function(e) {
			cli::cli_warn(c(
				"!" = "The HTML report could not be written. The CSV was still written.",
				"i" = conditionMessage(e)
			))
		}
	)
	invisible(path)
}

#' Can htmlwidgets make a self-contained page? It needs Pandoc, found the way rmarkdown finds it (internal)
#' @noRd
rmarkdown_pandoc_available <- function() {
	rlang::is_installed("rmarkdown") && isTRUE(rmarkdown::pandoc_available())
}
