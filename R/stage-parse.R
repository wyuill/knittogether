#' Read one stage of a round: every placeholder occurrence and its draft block (internal)
#'
#' Scans the Markdown of one stage (converted, cleaned, filled or rendered) and returns one row per placeholder
#' occurrence, with what the validation report needs to compare stages: whether it sits in an intact draft block,
#' where it is (heading path and the text either side), whether a tracked change deletes it, and a fingerprint of its
#' output.
#'
#' The text is read as one stream, as [clean_markdown()] does, so a block can span lines. Draft blocks are paired the
#' way `check_markers()` pairs them. Draft blocks with no placeholder in them, and end markers with no start, get rows
#' of their own with `token = NA`.
#'
#' Context is taken from a copy of the text in which every complete draft block is reduced to its placeholder and stray
#' markers are removed. The context of a placeholder is then the same in every stage, and a neighbouring block whose
#' output changes doesn't make it look moved.
#'
#' @param lines Character vector, one element per line.
#' @param placeholder_prefix,draft_mode_prefix,draft_mode_suffix As in [replace_placeholders()].
#' @param base_dir Folder that image links are relative to, used to find image files for fingerprints. `NULL` skips
#'   image fingerprints.
#' @param context_chars How many characters of context to keep on each side.
#'
#' @return A data frame with one row per occurrence (and per orphan block or stray end marker) and columns:
#'   * `token`: the placeholder, e.g. `placeholder_total` (`NA` for an orphan block or stray end),
#'   * `id`: the placeholder without its prefix,
#'   * `occurrence`: 1 for the first time this token appears, 2 for the second, and so on,
#'   * `line`: the line it is on,
#'   * `block_line`: the line its draft block starts on (`NA` if it is not in one),
#'   * `block`: the number of the draft block it is in, or `NA` if it is not in one,
#'   * `is_marker`: `TRUE` if it is the first placeholder in its block (the one the block is cleared back to),
#'   * `marker_first`: `TRUE` if nothing but white space comes between the start marker and this marker,
#'   * `problem`: `""`, or the block's problems: `"start-without-end"`, `"nested-start"`, `"no-placeholder"`,
#'     `"end-without-start"`, separated by `"; "`,
#'   * `heading`: the heading path, e.g. `"Results › Fuel economy"` (`""` before the first heading),
#'   * `context_before`, `context_after`: the text either side, with white space collapsed,
#'   * `tracked`: `"deleted"` or `"inserted"` if a tracked change (CriticMarkup) covers it, otherwise `""`,
#'   * `output_text`: the content of its block without the marker, with white space collapsed (`""` if none),
#'   * `image`, `caption`: the first image link in the block and its alt text (`NA` if none),
#'   * `fingerprint`: see `.fingerprint()` (`NA` if it isn't in a block with content),
#'   * `note`: why there's no fingerprint, if there should be one.
#' @keywords internal
#' @noRd
.parse_stage <- function(
	lines,
	placeholder_prefix = "placeholder_",
	draft_mode_prefix = "DRAFT_CONTENT_START",
	draft_mode_suffix = "DRAFT_CONTENT_END",
	base_dir = NULL,
	context_chars = 40L
) {
	txt <- paste(lines, collapse = "\n")
	token_pattern <- .token_pattern(placeholder_prefix)

	# Marker spans written by replace_placeholders(), or left by Word, become bare placeholders:
	# [placeholder_x]{custom-style="PlaceholderMarker"} -> placeholder_x
	txt <- gsub(paste0("\\[\\s*(", token_pattern, ")\\s*\\](\\{[^}\n]*\\})?"), "\\1", txt, perl = TRUE)

	positions <- function(m) if (m[1] == -1) integer() else as.integer(m)
	starts <- positions(gregexpr(draft_mode_prefix, txt, fixed = TRUE)[[1]])
	ends <- positions(gregexpr(draft_mode_suffix, txt, fixed = TRUE)[[1]])
	token_matches <- gregexpr(paste0("(?<![A-Za-z0-9_])", token_pattern, "(?![A-Za-z0-9_])"), txt, perl = TRUE)
	tokens <- data.frame(
		pos = positions(token_matches[[1]]),
		token = if (token_matches[[1]][1] == -1) character() else regmatches(txt, token_matches)[[1]],
		stringsAsFactors = FALSE
	)
	tokens$len <- nchar(tokens$token)
	start_len <- nchar(draft_mode_prefix)
	end_len <- nchar(draft_mode_suffix)

	# Pair the markers in order, as check_markers() does: a second start before an end is nested and swallowed into
	# the open block, and an end with no open block is stray
	events <- rbind(
		data.frame(pos = starts, type = rep("start", length(starts)), k = seq_along(starts), stringsAsFactors = FALSE),
		data.frame(pos = ends, type = rep("end", length(ends)), k = seq_along(ends), stringsAsFactors = FALSE),
		data.frame(pos = tokens$pos, type = rep("token", nrow(tokens)), k = seq_len(nrow(tokens)), stringsAsFactors = FALSE)
	)
	events <- events[order(events$pos), , drop = FALSE]

	blocks <- data.frame(start = integer(), end = integer(), nested = logical())
	nested_starts <- integer()
	stray_ends <- integer()
	tok_block <- rep(NA_integer_, nrow(tokens))
	open <- NA_integer_
	for (i in seq_len(nrow(events))) {
		ev <- events[i, ]
		if (ev$type == "start") {
			if (is.na(open)) {
				blocks[nrow(blocks) + 1L, ] <- list(ev$pos, NA_integer_, FALSE)
				open <- nrow(blocks)
			} else {
				blocks$nested[open] <- TRUE
				nested_starts <- c(nested_starts, ev$pos)
			}
		} else if (ev$type == "end") {
			if (is.na(open)) {
				stray_ends <- c(stray_ends, ev$pos)
			} else {
				blocks$end[open] <- ev$pos
				open <- NA_integer_
			}
		} else if (!is.na(open)) {
			tok_block[ev$k] <- open
		}
	}

	block_problem <- vapply(
		seq_len(nrow(blocks)),
		function(b) {
			p <- c(
				if (is.na(blocks$end[b])) "start-without-end",
				if (blocks$nested[b]) "nested-start",
				if (!any(tok_block == b, na.rm = TRUE)) "no-placeholder"
			)
			paste(p, collapse = "; ")
		},
		character(1)
	)

	# The reduced text: each complete block becomes its marker, and stray or unmatched markers are removed
	marker_of <- vapply(
		seq_len(nrow(blocks)),
		function(b) {
			k <- which(tok_block == b)
			if (length(k)) tokens$token[k[1]] else ""
		},
		character(1)
	)
	complete <- !is.na(blocks$end)
	# Start markers to remove: those of blocks with no end, and nested ones that aren't inside a complete block
	loose_starts <- c(
		blocks$start[!complete],
		nested_starts[!.in_spans(nested_starts, blocks[complete, , drop = FALSE], end_len)]
	)
	removed_from <- c(stray_ends, loose_starts)
	spans <- data.frame(
		from = c(blocks$start[complete], removed_from),
		to = c(
			blocks$end[complete] + end_len - 1L,
			stray_ends + end_len - 1L,
			loose_starts + start_len - 1L
		),
		repl = c(marker_of[complete], rep("", length(removed_from))),
		block = c(which(complete), rep(NA_integer_, length(removed_from))),
		stringsAsFactors = FALSE
	)
	spans <- spans[order(spans$from), , drop = FALSE]

	pieces <- character()
	cur <- 1L
	rl <- 0L
	spans$red_start <- integer(nrow(spans))
	for (i in seq_len(nrow(spans))) {
		piece <- substr(txt, cur, spans$from[i] - 1L)
		pieces <- c(pieces, piece, spans$repl[i])
		rl <- rl + nchar(piece)
		spans$red_start[i] <- rl + 1L
		rl <- rl + nchar(spans$repl[i])
		cur <- spans$to[i] + 1L
	}
	pieces <- c(pieces, substr(txt, cur, nchar(txt)))
	reduced <- paste(pieces, collapse = "")

	# Where a position outside every span lands in the reduced text
	removed <- (spans$to - spans$from + 1L) - nchar(spans$repl)
	to_reduced <- function(p) {
		before <- spans$to < p
		p - sum(removed[before])
	}

	# The text either side, without a part-word where it was cut
	context <- function(rp, len) {
		# Heading markers aren't part of the words around a placeholder
		norm <- function(x) trimws(gsub("\\s+", " ", gsub("(?m)^#{1,6}[ \t]+", "", x, perl = TRUE)))
		from <- rp - context_chars
		before <- substr(reduced, max(1L, from), rp - 1L)
		if (from > 1L && grepl("\\S", substr(reduced, from - 1L, from - 1L))) {
			before <- sub("^\\S*", "", before)
		}
		to <- rp + len + context_chars - 1L
		after <- substr(reduced, rp + len, to)
		if (to < nchar(reduced) && grepl("\\S", substr(reduced, to + 1L, to + 1L))) {
			after <- sub("\\S*$", "", after)
		}
		c(before = norm(before), after = norm(after))
	}

	# Line numbers and heading paths
	line_starts <- .line_starts(.split_lines(txt))
	line_of <- function(p) findInterval(p, line_starts)
	heading_at <- .heading_paths(.split_lines(txt))

	# Tracked changes: positions covered by a CriticMarkup deletion or insertion
	regions <- function(pattern) {
		m <- gregexpr(pattern, txt, perl = TRUE)[[1]]
		if (m[1] == -1) {
			return(matrix(integer(), ncol = 2))
		}
		cbind(as.integer(m), as.integer(m) + attr(m, "match.length") - 1L)
	}
	deleted <- rbind(regions("(?s)\\{--.*?--\\}"), regions("(?s)\\{~~.*?~>"))
	inserted <- rbind(regions("(?s)\\{\\+\\+.*?\\+\\+\\}"), regions("(?s)~>.*?~~\\}"))
	covered <- function(p, r) any(r[, 1] <= p & r[, 2] >= p)

	# Content of each complete block, without its marker
	block_content <- lapply(seq_len(nrow(blocks)), function(b) {
		if (!complete[b]) {
			return(list(text = "", raw = "", marker_first = NA))
		}
		inner_from <- blocks$start[b] + start_len
		inner <- substr(txt, inner_from, blocks$end[b] - 1L)
		k <- which(tok_block == b)
		marker_first <- NA
		if (length(k)) {
			lead <- substr(txt, inner_from, tokens$pos[k[1]] - 1L)
			marker_first <- !grepl("\\S", lead)
			rel <- tokens$pos[k[1]] - inner_from + 1L
			inner <- paste0(substr(inner, 1L, rel - 1L), substr(inner, rel + tokens$len[k[1]], nchar(inner)))
		}
		list(text = trimws(gsub("\\s+", " ", inner)), raw = inner, marker_first = marker_first)
	})

	row <- function(token, pos, len, block, rp) {
		bc <- if (!is.na(block)) block_content[[block]] else list(text = "", raw = "", marker_first = NA)
		img <- .first_image(bc$raw)
		fp <- if (nzchar(bc$text) || !is.na(img$path)) {
			.fingerprint(bc$raw, img$path, base_dir)
		} else {
			list(hash = NA_character_, note = "")
		}
		ctx <- context(rp, len)
		data.frame(
			pos = pos,
			token = token,
			id = if (is.na(token)) NA_character_ else substring(token, nchar(placeholder_prefix) + 1L),
			occurrence = NA_integer_,
			line = line_of(pos),
			block_line = if (is.na(block)) NA_integer_ else line_of(blocks$start[block]),
			block = block,
			is_marker = !is.na(token) && !is.na(block) && identical(marker_of[block], token) &&
				identical(tokens$pos[which(tok_block == block)[1]], pos),
			marker_first = if (!is.na(token) && !is.na(block)) bc$marker_first else NA,
			problem = if (is.na(block)) "" else block_problem[block],
			heading = heading_at[line_of(pos)],
			context_before = ctx[["before"]],
			context_after = ctx[["after"]],
			tracked = if (covered(pos, deleted)) "deleted" else if (covered(pos, inserted)) "inserted" else "",
			output_text = bc$text,
			image = img$path,
			caption = img$caption,
			fingerprint = fp$hash,
			note = fp$note,
			stringsAsFactors = FALSE
		)
	}

	rows <- list()
	for (k in seq_len(nrow(tokens))) {
		b <- tok_block[k]
		rp <- if (!is.na(b) && complete[b]) spans$red_start[match(b, spans$block)] else to_reduced(tokens$pos[k])
		rows[[length(rows) + 1L]] <- row(tokens$token[k], tokens$pos[k], tokens$len[k], b, rp)
	}
	# Blocks with no placeholder, and end markers with no start, get rows of their own so the report can show them
	for (b in which(!vapply(seq_len(nrow(blocks)), function(b) any(tok_block == b, na.rm = TRUE), logical(1)))) {
		rp <- if (complete[b]) spans$red_start[match(b, spans$block)] else to_reduced(blocks$start[b])
		rows[[length(rows) + 1L]] <- row(NA_character_, blocks$start[b], 0L, b, rp)
	}
	for (p in stray_ends) {
		r <- row(NA_character_, p, 0L, NA_integer_, spans$red_start[match(p, spans$from)])
		r$problem <- "end-without-start"
		rows[[length(rows) + 1L]] <- r
	}

	out <- do.call(rbind, c(list(cbind(pos = integer(), .empty_stage())), rows))
	out <- out[order(out$pos), , drop = FALSE]
	# Number each token's occurrences in the order they appear
	has_token <- !is.na(out$token)
	out$occurrence[has_token] <- vapply(
		which(has_token),
		function(i) sum(out$token[seq_len(i)] == out$token[i], na.rm = TRUE),
		integer(1)
	)
	rownames(out) <- NULL
	out[, names(.empty_stage())]
}

#' The columns of `.parse_stage()`, with no rows (internal)
#' @noRd
.empty_stage <- function() {
	data.frame(
		token = character(),
		id = character(),
		occurrence = integer(),
		line = integer(),
		block_line = integer(),
		block = integer(),
		is_marker = logical(),
		marker_first = logical(),
		problem = character(),
		heading = character(),
		context_before = character(),
		context_after = character(),
		tracked = character(),
		output_text = character(),
		image = character(),
		caption = character(),
		fingerprint = character(),
		note = character(),
		stringsAsFactors = FALSE
	)
}

#' Which positions fall inside a complete block (internal)
#' @noRd
.in_spans <- function(p, blocks, end_len) {
	vapply(p, function(x) any(blocks$start < x & blocks$end + end_len - 1L >= x), logical(1))
}

#' The heading path at each line (internal)
#'
#' @param lines Character vector, one element per line.
#' @return Character vector the same length as `lines`: the headings above each line, outermost first, joined by
#'   `" › "`. A heading line gets its own path. `""` before the first heading.
#' @noRd
.heading_paths <- function(lines) {
	is_heading <- .is_heading_line(lines)
	stack <- rep(NA_character_, 6L)
	out <- character(length(lines))
	for (i in seq_along(lines)) {
		if (is_heading[i]) {
			level <- nchar(sub("^(#{1,6}).*", "\\1", lines[i]))
			title <- sub("^#{1,6}[ \t]*", "", lines[i])
			# Drop closing hashes and attributes such as {#id .class}
			title <- trimws(sub("[ \t]+#+[ \t]*$", "", sub("[ \t]*\\{[^}]*\\}[ \t]*$", "", title)))
			stack[level] <- title
			if (level < 6L) {
				stack[(level + 1L):6L] <- NA_character_
			}
		}
		out[i] <- paste(stack[!is.na(stack)], collapse = " \u203a ")
	}
	out
}

#' The first image link in some Markdown (internal)
#'
#' @param x A single string.
#' @return A list with `path` and `caption` (the alt text), both `NA` if there's no image.
#' @noRd
.first_image <- function(x) {
	# Pandoc writes a path with spaces in angle brackets: ![alt](<media/my image.png>)
	m <- regmatches(x, regexec("!\\[((?:[^\\]\\\\]|\\\\.)*)\\]\\(\\s*(?:<([^>\n]+)>|([^)\\s]+))", x, perl = TRUE))[[1]]
	if (!length(m)) {
		return(list(path = NA_character_, caption = NA_character_))
	}
	list(path = if (nzchar(m[3])) m[3] else m[4], caption = trimws(gsub("\\s+", " ", m[2])))
}

#' A fingerprint of a block's output (internal)
#'
#' A plot's fingerprint is the hash of its image file, so a changed image is noticed even when the code behind it
#' didn't change. Other output (an inline value, a table) is fingerprinted by its text, with white space collapsed so
#' that a change in line wrapping doesn't count. A table is fingerprinted by its words in sorted order, because Pandoc
#' can reflow the cells of a grid table differently each time it writes it.
#'
#' @param raw The block's content, without its marker.
#' @param image Path of the block's first image, or `NA`.
#' @param base_dir Folder image paths are relative to. If the file isn't found there, `media/<file name>` in it is
#'   tried, for images copied into a round folder.
#' @return A list with `hash` (`NA` if it couldn't be made) and `note` (why not, or `""`).
#' @noRd
.fingerprint <- function(raw, image = NA_character_, base_dir = NULL) {
	if (!is.na(image)) {
		if (is.null(base_dir) && !.is_absolute_path(image)) {
			return(list(hash = NA_character_, note = "image not checked"))
		}
		candidates <- if (.is_absolute_path(image)) image else file.path(base_dir, c(image, file.path("media", basename(image))))
		found <- candidates[file.exists(candidates)]
		if (!length(found)) {
			return(list(hash = NA_character_, note = paste0("image file not found: ", image)))
		}
		return(list(hash = rlang::hash_file(found[[1]]), note = ""))
	}

	lines <- .split_lines(raw)
	is_table <- sum(grepl("^\\s*[|+]", lines)) >= 2L
	if (is_table) {
		words <- strsplit(gsub("[|+=:-]", " ", raw), "\\s+")[[1]]
		words <- sort(words[nzchar(words)])
		return(list(hash = rlang::hash(paste(words, collapse = " ")), note = ""))
	}
	list(hash = rlang::hash(trimws(gsub("\\s+", " ", raw))), note = "")
}

#' Broken draft blocks, one row each (internal)
#'
#' `.parse_stage()` gives a row per placeholder, so a block with two placeholders in it (as a nested block has) would
#' be reported twice. Stray end markers have no block, so each keeps its own row.
#'
#' @param lines Character vector, one element per line.
#' @inheritParams .parse_stage
#' @return The `.parse_stage()` rows for broken blocks, with `line` set to where the block starts.
#' @noRd
.broken_blocks <- function(lines, placeholder_prefix, draft_mode_prefix, draft_mode_suffix) {
	occurrences <- .parse_stage(
		lines,
		placeholder_prefix = placeholder_prefix,
		draft_mode_prefix = draft_mode_prefix,
		draft_mode_suffix = draft_mode_suffix
	)
	broken <- occurrences[nzchar(occurrences$problem), , drop = FALSE]
	broken <- broken[is.na(broken$block) | !duplicated(broken$block), , drop = FALSE]
	# The start marker is what the writer has to find and fix, so point at it rather than at the placeholder
	broken$line <- ifelse(is.na(broken$block_line), broken$line, broken$block_line)
	broken
}

#' Broken draft blocks, as messages for clean_markdown() (internal)
#'
#' @param lines Character vector, one element per line.
#' @inheritParams .parse_stage
#' @return A character vector named `"x"`, one cli bullet per broken block (empty if none).
#' @noRd
.draft_problems <- function(lines, placeholder_prefix, draft_mode_prefix, draft_mode_suffix) {
	broken <- .broken_blocks(lines, placeholder_prefix, draft_mode_prefix, draft_mode_suffix)
	if (!nrow(broken)) {
		return(character())
	}

	msgs <- vapply(seq_len(nrow(broken)), function(i) {
		block <- broken[i, ]
		problems <- strsplit(block$problem, "; ", fixed = TRUE)[[1]]
		what <- if (is.na(block$token)) "a draft block" else paste0("the block for ", block$token)
		# Each message says what clearing would do to the writer's text, which is why it matters
		parts <- vapply(problems, function(problem) {
			switch(problem,
				"start-without-end" = paste0(what, " has no ", draft_mode_suffix, ", so it and everything after it can't be cleared"),
				"nested-start" = paste0("a second ", draft_mode_prefix, " inside ", what, ", so the two blocks would be cleared as one"),
				"no-placeholder" = "a draft block with no placeholder (its marker was deleted), so its content can't be refilled",
				"end-without-start" = paste0(draft_mode_suffix, " with no ", draft_mode_prefix, " before it"),
				problem
			)
		}, character(1))
		paste0("line ", block$line, ": ", paste(parts, collapse = "; "))
	}, character(1))

	# cli reads braces as code, and the markers are the user's own text
	msgs <- gsub("}", "}}", gsub("{", "{{", msgs, fixed = TRUE), fixed = TRUE)
	names(msgs) <- rep("x", length(msgs))
	msgs
}
