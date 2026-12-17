#' Read one stage of a round: every placeholder occurrence and its draft block (internal)
#'
#' Scans the Markdown of one stage (converted, cleaned, filled or rendered) and returns one row per placeholder
#' occurrence, with what the validation report needs to compare stages: whether it sits in an intact draft block,
#' where it is (heading path and the text either side), whether a tracked change deletes it, and a fingerprint of its
#' output.
#'
#' The text is read as one stream, as [clean_markdown()] does, so a block can span lines. [check_markers()] and
#' `clean_markdown()`'s broken-block check use this too, so all agree on which blocks are broken. Draft blocks with no
#' placeholder in them, and end markers with no start, get rows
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
	# The steps:
	# 1. Make every placeholder look alike, whether or not it still has its marker span.
	# 2. Find the placeholders and draft markers, and pair the markers into blocks the way clean_markdown() does.
	# 3. Say what's wrong with each block.
	# 4. Collapse each block to its placeholder in a copy of the text, and take context from that copy, so it reads
	#    the same in every stage.
	# 5. Make one row per placeholder, plus rows for blocks with no placeholder and end markers with no start.

	# Step 1. Marker spans written by replace_placeholders(), or left by Word, become bare placeholders:
	token_pattern <- .token_pattern(placeholder_prefix)
	# [placeholder_x]{custom-style="PlaceholderMarker"} -> placeholder_x
	txt <- gsub(paste0("\\[\\s*(", token_pattern, ")\\s*\\](\\{[^}\n]*\\})?"), "\\1", paste(lines, collapse = "\n"), perl = TRUE)

	# Step 2. Whole words only, so placeholder_plot isn't found inside placeholder_plot_2
	token_matches <- gregexpr(paste0("(?<![A-Za-z0-9_])", token_pattern, "(?![A-Za-z0-9_])"), txt, perl = TRUE)
	tokens <- data.frame(pos = .match_positions(token_matches), token = regmatches(txt, token_matches)[[1]], stringsAsFactors = FALSE)
	tokens$len <- nchar(tokens$token)
	markers <- .pair_markers(txt, draft_mode_prefix, draft_mode_suffix, tokens$pos)
	blocks <- markers$blocks
	token_block <- markers$token_block

	# Step 3. The first placeholder in a block is the one clean_markdown() turns the block back into, so a block
	# without one can't be refilled
	blocks$first_token <- vapply(seq_len(nrow(blocks)), function(b) which(token_block == b)[1], integer(1))
	blocks$marker <- ifelse(is.na(blocks$first_token), "", tokens$token[blocks$first_token])
	blocks$complete <- !is.na(blocks$end)
	blocks$problem <- vapply(seq_len(nrow(blocks)), function(b) {
		paste(
			c(
				if (!blocks$complete[b]) "start-without-end",
				if (blocks$nested[b]) "nested-start",
				if (is.na(blocks$first_token[b])) "no-placeholder"
			),
			collapse = "; "
		)
	}, character(1))

	# Step 4. A nested start inside a complete block is removed with the block; one in a block with no end is removed
	# on its own, like the block's own start marker.
	loose_starts <- c(blocks$start[!blocks$complete], markers$nested$pos[!blocks$complete[markers$nested$block]])
	reduced <- .reduce_text(txt, blocks, markers$stray_ends, loose_starts, nchar(draft_mode_prefix), nchar(draft_mode_suffix))
	spans <- reduced$spans
	# A complete block's context is taken around its marker in the reduced text; anything else is located by
	# shifting its position back past what was removed before it
	position_in_reduced <- function(pos, block) {
		if (!is.na(block) && blocks$complete[block]) {
			return(spans$reduced_start[match(block, spans$block)])
		}
		removed <- (spans$to - spans$from + 1L) - nchar(spans$replacement)
		pos - sum(removed[spans$to < pos])
	}

	# Step 5. Positions are character offsets in the whole text, so the report needs them turned into line numbers
	line_starts <- .line_starts(.split_lines(txt))
	line_of <- function(pos) findInterval(pos, line_starts)
	heading_at <- .heading_paths(.split_lines(txt))
	tracked <- .tracked_regions(txt)
	no_content <- list(text = "", raw = "", marker_first = NA)
	contents <- lapply(seq_len(nrow(blocks)), function(b) {
		if (!blocks$complete[b]) no_content else .block_content(txt, blocks[b, ], tokens, nchar(draft_mode_prefix))
	})

	occurrence_row <- function(token, pos, len, block) {
		content <- if (is.na(block)) no_content else contents[[block]]
		image <- .first_image(content$raw)
		# Nothing to fingerprint in an empty block, and that's not worth a note: the status says it's empty
		fingerprint <- if (nzchar(content$text) || !is.na(image$path)) {
			.fingerprint(content$raw, image$path, base_dir)
		} else {
			list(hash = NA_character_, note = "")
		}
		around <- .text_context(reduced$text, position_in_reduced(pos, block), len, context_chars)
		in_block <- !is.na(token) && !is.na(block)
		data.frame(
			pos = pos,
			token = token,
			id = if (is.na(token)) NA_character_ else substring(token, nchar(placeholder_prefix) + 1L),
			occurrence = NA_integer_,
			line = line_of(pos),
			block_line = if (is.na(block)) NA_integer_ else line_of(blocks$start[block]),
			block = block,
			is_marker = in_block && identical(tokens$pos[blocks$first_token[block]], pos),
			marker_first = if (in_block) content$marker_first else NA,
			problem = if (is.na(block)) "" else blocks$problem[block],
			heading = heading_at[line_of(pos)],
			context_before = around[["before"]],
			context_after = around[["after"]],
			tracked = .tracked_at(pos, tracked),
			output_text = content$text,
			image = image$path,
			caption = image$caption,
			fingerprint = fingerprint$hash,
			note = fingerprint$note,
			stringsAsFactors = FALSE
		)
	}

	rows <- c(
		lapply(seq_len(nrow(tokens)), function(k) occurrence_row(tokens$token[k], tokens$pos[k], tokens$len[k], token_block[k])),
		# Blocks with no placeholder, and end markers with no start, get rows of their own so the report can show them
		lapply(which(is.na(blocks$first_token)), function(b) occurrence_row(NA_character_, blocks$start[b], 0L, b)),
		lapply(markers$stray_ends, function(pos) {
			stray <- occurrence_row(NA_character_, pos, 0L, NA_integer_)
			stray$problem <- "end-without-start"
			stray
		})
	)

	out <- do.call(rbind, c(list(cbind(pos = integer(), .empty_stage())), rows))
	out <- out[order(out$pos), , drop = FALSE]
	has_token <- !is.na(out$token)
	out$occurrence[has_token] <- .running_count(out$token[has_token])
	rownames(out) <- NULL
	out[, names(.empty_stage())]
}

#' Where each match of `gregexpr()` starts, as an integer vector that's empty when nothing matched (internal)
#' @noRd
.match_positions <- function(matches) {
	pos <- as.integer(matches[[1]])
	pos[pos != -1L]
}

#' 1 for the first time each value appears, 2 for the second, and so on (internal)
#' @noRd
.running_count <- function(x) {
	if (!length(x)) {
		return(integer())
	}
	as.integer(unsplit(lapply(split(x, x), seq_along), x))
}

#' Pair start and end markers, in order, and say which block each placeholder is in (internal)
#'
#' Paired as clean_markdown() reads them: a second start before an end is nested and swallowed into the open block,
#' and an end with no open block is stray.
#'
#' @param token_pos Where each placeholder starts.
#' @return A list with `blocks` (a data frame of `start`, `end` (`NA` if none) and `nested`), `nested` (a data frame of
#'   each nested start's `pos` and the `block` it's in), `stray_ends` (positions) and `token_block` (each
#'   placeholder's block, or `NA`).
#' @noRd
.pair_markers <- function(txt, start_marker, end_marker, token_pos) {
	starts <- .match_positions(gregexpr(start_marker, txt, fixed = TRUE))
	ends <- .match_positions(gregexpr(end_marker, txt, fixed = TRUE))
	events <- data.frame(
		pos = c(starts, ends, token_pos),
		type = rep(c("start", "end", "token"), c(length(starts), length(ends), length(token_pos))),
		k = c(seq_along(starts), seq_along(ends), seq_along(token_pos)),
		stringsAsFactors = FALSE
	)
	events <- events[order(events$pos), , drop = FALSE]

	blocks <- data.frame(start = integer(), end = integer(), nested = logical())
	nested <- data.frame(pos = integer(), block = integer())
	stray_ends <- integer()
	token_block <- rep(NA_integer_, length(token_pos))
	open <- NA_integer_
	for (i in seq_len(nrow(events))) {
		pos <- events$pos[i]
		type <- events$type[i]
		if (type == "token") {
			token_block[events$k[i]] <- open
		} else if (type == "end" && is.na(open)) {
			stray_ends <- c(stray_ends, pos)
		} else if (type == "end") {
			blocks$end[open] <- pos
			open <- NA_integer_
		} else if (!is.na(open)) {
			blocks$nested[open] <- TRUE
			nested[nrow(nested) + 1L, ] <- list(pos, open)
		} else {
			blocks[nrow(blocks) + 1L, ] <- list(pos, NA_integer_, FALSE)
			open <- nrow(blocks)
		}
	}
	list(blocks = blocks, nested = nested, stray_ends = stray_ends, token_block = token_block)
}

#' The text with each complete draft block reduced to its marker, and stray markers removed (internal)
#'
#' @return A list with `text` and `spans`: what was replaced (`from`, `to`, `replacement`, `block`) and where each
#'   replacement starts in the reduced text (`reduced_start`).
#' @noRd
.reduce_text <- function(txt, blocks, stray_ends, loose_starts, start_len, end_len) {
	complete <- blocks$complete
	n_removed <- length(stray_ends) + length(loose_starts)
	spans <- data.frame(
		from = c(blocks$start[complete], stray_ends, loose_starts),
		to = c(blocks$end[complete] + end_len - 1L, stray_ends + end_len - 1L, loose_starts + start_len - 1L),
		replacement = c(blocks$marker[complete], rep("", n_removed)),
		block = c(which(complete), rep(NA_integer_, n_removed)),
		stringsAsFactors = FALSE
	)
	spans <- spans[order(spans$from), , drop = FALSE]

	# The text before each span, and after the last one
	gaps <- substring(txt, c(1L, spans$to + 1L), c(spans$from - 1L, nchar(txt)))
	n <- nrow(spans)
	before_span <- gaps[seq_len(n)]
	spans$reduced_start <- cumsum(nchar(before_span)) + cumsum(c(0L, nchar(spans$replacement)))[seq_len(n)] + 1L
	list(text = paste(c(rbind(before_span, spans$replacement), gaps[n + 1L]), collapse = ""), spans = spans)
}

#' The text either side of a placeholder, without a part-word where it was cut (internal)
#'
#' Heading marks are dropped and white space collapsed, so a heading being re-wrapped or re-levelled doesn't look like
#' the placeholder moved.
#'
#' @param text The reduced text.
#' @param pos Where the placeholder starts in it, and `len` how long it is.
#' @noRd
.text_context <- function(text, pos, len, chars) {
	tidy <- function(x) trimws(gsub("\\s+", " ", gsub("(?m)^#{1,6}[ \t]+", "", x, perl = TRUE)))
	from <- pos - chars
	before <- substr(text, max(1L, from), pos - 1L)
	if (from > 1L && grepl("\\S", substr(text, from - 1L, from - 1L))) {
		before <- sub("^\\S*", "", before)
	}
	to <- pos + len + chars - 1L
	after <- substr(text, pos + len, to)
	if (to < nchar(text) && grepl("\\S", substr(text, to + 1L, to + 1L))) {
		after <- sub("\\S*$", "", after)
	}
	c(before = tidy(before), after = tidy(after))
}

#' Where tracked changes (CriticMarkup) delete or insert text (internal)
#'
#' A substitution `{~~old~>new~~}` deletes its old half and inserts its new half.
#'
#' @return A list of two-column matrices of start and end positions: `deleted` and `inserted`.
#' @noRd
.tracked_regions <- function(txt) {
	regions <- function(pattern) {
		m <- gregexpr(pattern, txt, perl = TRUE)[[1]]
		if (m[1] == -1) {
			return(matrix(integer(), ncol = 2))
		}
		cbind(as.integer(m), as.integer(m) + attr(m, "match.length") - 1L)
	}
	list(
		deleted = rbind(regions("(?s)\\{--.*?--\\}"), regions("(?s)\\{~~.*?~>")),
		inserted = rbind(regions("(?s)\\{\\+\\+.*?\\+\\+\\}"), regions("(?s)~>.*?~~\\}"))
	)
}

#' `"deleted"`, `"inserted"` or `""`: the tracked change covering a position (internal)
#' @noRd
.tracked_at <- function(pos, tracked) {
	covered <- function(region) any(region[, 1] <= pos & region[, 2] >= pos)
	if (covered(tracked$deleted)) "deleted" else if (covered(tracked$inserted)) "inserted" else ""
}

#' A complete block's content, without its marker (internal)
#'
#' @param block One row of the blocks table.
#' @return A list with `text` (white space collapsed, for showing and comparing), `raw` (for finding images and
#'   fingerprinting tables) and `marker_first` (whether only white space comes before the marker, or `NA` if there's
#'   no placeholder).
#' @noRd
.block_content <- function(txt, block, tokens, start_len) {
	inner_from <- block$start + start_len
	inner <- substr(txt, inner_from, block$end - 1L)
	marker_first <- NA
	k <- block$first_token
	if (!is.na(k)) {
		marker_first <- !grepl("\\S", substr(txt, inner_from, tokens$pos[k] - 1L))
		rel <- tokens$pos[k] - inner_from + 1L
		inner <- paste0(substr(inner, 1L, rel - 1L), substr(inner, rel + tokens$len[k], nchar(inner)))
	}
	list(text = trimws(gsub("\\s+", " ", inner)), raw = inner, marker_first = marker_first)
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
