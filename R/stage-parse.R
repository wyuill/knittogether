#' Read one stage of a round: every placeholder, and its draft block (internal)
#'
#' Reads the Markdown of one stage (converted, cleaned, filled or rendered) and returns a row for each placeholder in
#' it. Each row has what the validation report needs to compare stages: whether the placeholder is an intact draft
#' block, where it is (the headings above it and the text either side), whether a tracked change deletes it, and a
#' fingerprint of its output.
#'
#' A placeholder is one of:
#' * bare, such as `placeholder_plot`: the writer's placeholder, or a cleared block, waiting to be filled,
#' * a draft block, `placeholder_start_plot ... placeholder_end_plot`: filled content between two fences that name
#'   its ID. An empty pair is a placeholder the writer typed as fences.
#'
#' The text is read as one string, as [clean_markdown()] reads it, so a block can span lines. [check_drafts()] and
#' `clean_markdown()` use this to find broken blocks too, so all three agree on which blocks are broken. A bare
#' placeholder inside a complete block is part of its content, not a placeholder of its own.
#'
#' The text either side of a placeholder is taken from a copy of the document in which every complete draft block
#' has been shrunk to its bare placeholder. That way the text around a placeholder reads the same in every stage,
#' and a neighbouring block whose output changed doesn't make it look as if the placeholder moved.
#'
#' @param lines Character vector, one element per line.
#' @param placeholder_prefix As in [replace_placeholders()].
#' @param base_dir Folder that image links are relative to, used to find image files for fingerprints. `NULL` skips
#'   image fingerprints.
#' @param context_chars How many characters of context to keep on each side.
#'
#' @return A data frame with a row for each placeholder: each draft block (complete or not), each end fence with no
#'   start, and each bare placeholder outside a complete block. Its columns:
#'   * `token`: the bare placeholder, such as `placeholder_total`,
#'   * `id`: the placeholder without its prefix,
#'   * `occurrence`: 1 the first time this placeholder appears, 2 the second time, and so on,
#'   * `line`: the line it starts on (its start fence, for a block),
#'   * `block_line`: the line its draft block starts on (`NA` if it is not a block),
#'   * `block`: the number of its draft block, or `NA` if it is not a block,
#'   * `problem`: `""`, or what's wrong with its block: `"start-without-end"`, `"nested-start"`, `"mismatched-end"`,
#'     `"end-without-start"`, separated by `"; "`,
#'   * `end_token`: the fence that closed its block, if that fence names another placeholder (`NA` otherwise),
#'   * `heading`: the headings it sits under, such as `"Results › Fuel economy"` (`""` before the first heading),
#'   * `context_before`, `context_after`: the text either side, with white space collapsed,
#'   * `tracked`: `"deleted"` or `"inserted"` if a tracked change (CriticMarkup) covers it, otherwise `""`,
#'   * `output_text`: the content of its block, with white space collapsed (`""` if none),
#'   * `image`, `caption`: the first image link in the block and its alt text (`NA` if none),
#'   * `fingerprint`: see `.fingerprint()` (`NA` if it isn't a block with content),
#'   * `note`: why there's no fingerprint, if there should be one.
#' @keywords internal
#' @noRd
.parse_stage <- function(lines, placeholder_prefix = "placeholder_", base_dir = NULL, context_chars = 40L) {
	# The steps:
	# 1. Make every placeholder look alike: old-style blocks get fences, and Word styling is removed.
	# 2. Find the fences and bare placeholders, and pair the fences into blocks.
	# 3. Say what's wrong with each block.
	# 4. Shrink each block to its bare placeholder in a copy of the text, and take context from that copy, so it reads
	#    the same in every stage.
	# 5. Make one row per placeholder.
	txt <- .normalise_placeholders(paste(lines, collapse = "\n"), placeholder_prefix)
	parsed <- .pair_fences(txt, placeholder_prefix)
	blocks <- parsed$blocks
	words <- parsed$words

	# Step 4. Fences that belong to no complete block are removed on their own: end fences with no start, the start
	# of a block with no end, and any second start inside such a block. A second start inside a complete block goes
	# with the rest of the block.
	incomplete <- !blocks$complete
	nested_loose <- parsed$nested[!blocks$complete[parsed$nested$block], , drop = FALSE]
	loose <- rbind(
		data.frame(pos = blocks$start[incomplete], len = blocks$start_len[incomplete]),
		data.frame(pos = nested_loose$pos, len = nested_loose$len),
		data.frame(pos = parsed$stray$pos, len = parsed$stray$len)
	)
	complete <- blocks[blocks$complete, , drop = FALSE]
	reduced <- .reduce_text(
		txt,
		from = c(complete$start, loose$pos),
		to = c(complete$end + complete$end_len - 1L, loose$pos + loose$len - 1L),
		# paste0() with no IDs would still give the prefix
		replacement = c(sprintf("%s%s", rep(placeholder_prefix, nrow(complete)), complete$id), rep("", nrow(loose))),
		block = c(which(blocks$complete), rep(NA_integer_, nrow(loose)))
	)
	spans <- reduced$spans
	# Where something now sits in the shrunk copy. A complete block has become its placeholder, so its text either
	# side is read from around that. Anything else has moved back by however much was removed before it.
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
	no_content <- list(text = "", raw = "", image = NA_character_, caption = NA_character_)

	occurrence_row <- function(id, pos, block, problem = "") {
		token <- paste0(placeholder_prefix, id)
		content <- if (!is.na(block) && blocks$complete[block]) .block_content(txt, blocks[block, ]) else no_content
		# Nothing to fingerprint in an empty block, and that's not worth a note: the status says it's empty
		fingerprint <- if (nzchar(content$text) || !is.na(content$image)) {
			.fingerprint(content$raw, content$image, base_dir)
		} else {
			list(hash = NA_character_, note = "")
		}
		around <- .text_context(reduced$text, position_in_reduced(pos, block), nchar(token), context_chars)
		end_id <- if (is.na(block)) NA_character_ else blocks$end_id[block]
		data.frame(
			pos = pos,
			token = token,
			id = id,
			occurrence = NA_integer_,
			line = line_of(pos),
			block_line = if (is.na(block)) NA_integer_ else line_of(blocks$start[block]),
			block = block,
			problem = problem,
			end_token = if (!is.na(end_id) && end_id != id) paste0(placeholder_prefix, end_id) else NA_character_,
			heading = heading_at[line_of(pos)],
			context_before = around[["before"]],
			context_after = around[["after"]],
			tracked = "",
			output_text = content$text,
			image = content$image,
			caption = content$caption,
			fingerprint = fingerprint$hash,
			note = fingerprint$note,
			stringsAsFactors = FALSE
		)
	}

	# A bare placeholder inside a complete block is part of its content. One after a start with no end is still a
	# placeholder the writer has: the block it seems to be in is broken, not real.
	in_complete <- !is.na(words$block) & blocks$complete[words$block]
	bare <- words[words$type == "token" & !in_complete, , drop = FALSE]
	rows <- c(
		lapply(seq_len(nrow(blocks)), function(b) occurrence_row(blocks$id[b], blocks$start[b], b, blocks$problem[b])),
		lapply(seq_len(nrow(parsed$stray)), function(k) {
			occurrence_row(parsed$stray$id[k], parsed$stray$pos[k], NA_integer_, "end-without-start")
		}),
		lapply(seq_len(nrow(bare)), function(k) occurrence_row(bare$id[k], bare$pos[k], NA_integer_))
	)

	out <- do.call(rbind, c(list(cbind(pos = integer(), .empty_stage())), rows))
	out <- out[order(out$pos), , drop = FALSE]
	out$tracked <- .tracked_at(txt, out$pos)
	out$occurrence <- .running_count(out$token)
	rownames(out) <- NULL
	out[, names(.empty_stage())]
}

#' Bring placeholders to one form before they're read (internal)
#'
#' * Draft blocks written before fences named their placeholder, `DRAFT_CONTENT_START <marker> ...
#'   DRAFT_CONTENT_END`, get fences named after their marker, so a document from an earlier version can still be
#'   cleared and refilled. One whose `DRAFT_CONTENT_END` is missing, before the next `DRAFT_CONTENT_START` or the end
#'   of the text, gets only a start fence, so it's reported as broken rather than cleared along with whatever follows
#'   it. A block of that kind with no marker is left as it is.
#' * With `styling = TRUE`, Word styling and formatting around a placeholder or fence, as in
#'   `[placeholder_x]{custom-style="..."}` or `**placeholder_x**`, are removed, as [clean_markdown()] removes them.
#'   A link, or a bookmark with an `#id`, is left as it is.
#'
#' Line breaks are kept, so line numbers in the result are those of the original.
#'
#' @param txt The whole text, lines joined by `\n`.
#' @inheritParams .parse_stage
#' @param styling Whether to remove styling too.
#' @return The text.
#' @keywords internal
#' @noRd
.normalise_placeholders <- function(txt, placeholder_prefix, styling = TRUE) {
	placeholder_pattern <- .placeholder_pattern(placeholder_prefix)
	styled <- .styled_placeholder_pattern(placeholder_prefix)
	# Each block stops at its own end, or before the next start if its end is missing, so a block that lost its end
	# never swallows the text after it
	legacy <- "(?s)DRAFT_CONTENT_START(?:(?!DRAFT_CONTENT_START).)*?(?:DRAFT_CONTENT_END|(?=DRAFT_CONTENT_START)|\\z)"
	txt <- .replace_matches(txt, legacy, function(block) {
		has_end <- endsWith(block, "DRAFT_CONTENT_END")
		end_len <- if (has_end) nchar("DRAFT_CONTENT_END") else 0L
		inner <- substr(block, nchar("DRAFT_CONTENT_START") + 1L, nchar(block) - end_len)
		marker <- regexpr(paste0(styled, "|", placeholder_pattern), inner, perl = TRUE)
		if (marker == -1L) {
			return(block)
		}
		found <- regmatches(inner, marker)
		id <- substring(gsub(styled, "\\1", found, perl = TRUE), nchar(placeholder_prefix) + 1L)
		regmatches(inner, marker) <- ""
		paste0(placeholder_prefix, "start_", id, inner, if (has_end) paste0(placeholder_prefix, "end_", id))
	})
	if (!styling) {
		return(txt)
	}
	.strip_placeholder_styling(txt, placeholder_prefix)
}

#' Find fences and bare placeholders, and pair the fences into blocks (internal)
#'
#' A start fence is closed by the next end fence. A second start before then is "nested": it becomes part of the
#' block already open. An end fence that names another placeholder still closes the block, but the block is broken.
#' An end fence with no block open is "stray".
#'
#' @param txt The normalised text.
#' @inheritParams .parse_stage
#' @return A list with:
#'   * `words`: every fence and bare placeholder: `pos`, `len`, `type` (`"start"`, `"end"` or `"token"`), `id`, and
#'     `block` (the block it's in or closes, or `NA`),
#'   * `blocks`: each block's `id`, `start`, `start_len`, `end` (`NA` if it has none), `end_len`, `end_id` (the ID its
#'     end fence names), `nested`, `complete` and `problem`,
#'   * `nested`: each second start's `pos`, `len` and the `block` it's in,
#'   * `stray`: the `pos`, `len` and `id` of end fences with no start.
#' @keywords internal
#' @noRd
.pair_fences <- function(txt, placeholder_prefix) {
	matches <- gregexpr(.placeholder_pattern(placeholder_prefix), txt, perl = TRUE)
	found <- regmatches(txt, matches)[[1]]
	rest <- substring(found, nchar(placeholder_prefix) + 1L)
	type <- ifelse(grepl("^start_.", rest), "start", ifelse(grepl("^end_.", rest), "end", "token"))
	words <- data.frame(
		pos = .match_positions(matches),
		len = nchar(found),
		type = type,
		id = ifelse(type == "start", substring(rest, 7L), ifelse(type == "end", substring(rest, 5L), rest)),
		block = rep(NA_integer_, length(found)),
		stringsAsFactors = FALSE
	)

	n <- sum(words$type == "start")
	blocks <- data.frame(
		id = character(n),
		start = integer(n),
		start_len = integer(n),
		end = rep(NA_integer_, n),
		end_len = rep(NA_integer_, n),
		end_id = rep(NA_character_, n),
		nested = logical(n),
		stringsAsFactors = FALSE
	)
	n_blocks <- 0L
	nested <- integer()
	stray <- integer()
	open <- NA_integer_
	for (i in seq_len(nrow(words))) {
		type <- words$type[i]
		if (type == "start" && is.na(open)) {
			n_blocks <- n_blocks + 1L
			open <- n_blocks
			blocks[open, c("id", "start", "start_len")] <- list(words$id[i], words$pos[i], words$len[i])
		} else if (type == "start") {
			blocks$nested[open] <- TRUE
			nested <- c(nested, i)
		} else if (type == "end" && is.na(open)) {
			stray <- c(stray, i)
			next
		} else if (type == "end") {
			blocks[open, c("end", "end_len", "end_id")] <- list(words$pos[i], words$len[i], words$id[i])
			words$block[i] <- open
			open <- NA_integer_
			next
		}
		words$block[i] <- open
	}
	blocks <- blocks[seq_len(n_blocks), , drop = FALSE]
	blocks$complete <- !is.na(blocks$end)
	mismatched <- blocks$complete & blocks$end_id != blocks$id
	blocks$problem <- vapply(
		seq_len(nrow(blocks)),
		function(b) {
			paste(
				c(
					if (!blocks$complete[b]) "start-without-end",
					if (blocks$nested[b]) "nested-start",
					if (mismatched[b]) "mismatched-end"
				),
				collapse = "; "
			)
		},
		character(1)
	)
	list(
		words = words,
		blocks = blocks,
		nested = data.frame(pos = words$pos[nested], len = words$len[nested], block = words$block[nested]),
		stray = data.frame(pos = words$pos[stray], len = words$len[stray], id = words$id[stray], stringsAsFactors = FALSE)
	)
}

#' Turn each draft block back into its bare placeholder (internal)
#'
#' A complete block, from its start fence to the end fence for the same placeholder, is replaced by the placeholder,
#' so it can be filled again. Text around a block, such as punctuation after the end fence, is kept. A broken block
#' (no end, a second start inside it, or an end fence for another placeholder) is left as it is, along with any stray
#' fence: clearing it could take the writer's text with it.
#'
#' Used by [clean_markdown()], [diff_drafts()] and [replace_placeholders()], so they all read draft blocks the same
#' way, and the same way as `.parse_stage()`.
#'
#' @param lines Character vector of lines.
#' @inheritParams .parse_stage
#' @param styling Whether to remove styling from placeholders and fences first (see `.normalise_placeholders()`).
#'   Without it, a styled block becomes its placeholder in the same style.
#' @return Character vector of lines.
#' @keywords internal
#' @noRd
.clear_draft_stream <- function(lines, placeholder_prefix = "placeholder_", styling = TRUE) {
	txt <- .normalise_placeholders(paste(lines, collapse = "\n"), placeholder_prefix, styling)
	blocks <- .pair_fences(txt, placeholder_prefix)$blocks
	clear <- blocks[blocks$complete & !blocks$nested & blocks$end_id == blocks$id, , drop = FALSE]
	if (!nrow(clear)) {
		return(.split_lines(txt))
	}
	reduced <- .reduce_text(
		txt,
		from = clear$start,
		to = clear$end + clear$end_len - 1L,
		replacement = paste0(placeholder_prefix, clear$id),
		block = seq_len(nrow(clear))
	)
	.split_lines(reduced$text)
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

#' A copy of the text with pieces replaced (internal)
#'
#' @param from,to Where each piece starts and ends in `txt`. Pieces mustn't overlap.
#' @param replacement What each piece becomes.
#' @param block The block each piece is, or `NA`, kept so a block can be found in the result.
#' @return A list with the new `text`, and `spans`: a data frame of the pieces, sorted by `from`, with columns `from`,
#'   `to`, `replacement`, `block` and `reduced_start` (where the replacement starts in the new text).
#' @noRd
.reduce_text <- function(txt, from, to, replacement, block) {
	spans <- data.frame(from = from, to = to, replacement = replacement, block = block, stringsAsFactors = FALSE)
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

#' The tracked change (CriticMarkup) covering each position: `"deleted"`, `"inserted"` or `""` (internal)
#'
#' A substitution `{~~old~>new~~}` deletes its old half and inserts its new half.
#'
#' @param txt The whole text.
#' @param pos Character positions in it.
#' @noRd
.tracked_at <- function(txt, pos) {
	covered <- function(patterns) {
		hits <- lapply(patterns, function(p) gregexpr(p, txt, perl = TRUE)[[1]])
		starts <- unlist(lapply(hits, function(m) m[m != -1L]))
		ends <- unlist(lapply(hits, function(m) (m + attr(m, "match.length") - 1L)[m != -1L]))
		vapply(pos, function(p) any(starts <= p & ends >= p), logical(1))
	}
	out <- rep("", length(pos))
	out[covered(c("(?s)\\{\\+\\+.*?\\+\\+\\}", "(?s)~>.*?~~\\}"))] <- "inserted"
	out[covered(c("(?s)\\{--.*?--\\}", "(?s)\\{~~.*?~>"))] <- "deleted"
	out
}

#' A complete block's content, between its fences (internal)
#'
#' @param block One row of the blocks table from `.pair_fences()`.
#' @return A list with:
#'   * `text`: white space collapsed, for showing and comparing,
#'   * `raw`: for fingerprinting,
#'   * `image` and `caption`: the first image's path and its caption, or `NA`. The caption is the image's alt text,
#'     or if that's empty, the other text in the block: Quarto writes a figure's caption, such as "Figure 1: Fuel
#'     economy", under the image rather than as its alt text. A plot is fingerprinted by its image file, and its
#'     caption is what the report shows.
#' @noRd
.block_content <- function(txt, block) {
	inner <- substr(txt, block$start + block$start_len, block$end - 1L)
	# Pandoc writes a path with spaces in angle brackets: ![alt](<media/my image.png>)
	image_pattern <- "!\\[((?:[^\\]\\\\]|\\\\.)*)\\]\\(\\s*(?:<([^>\n]+)>|([^)\\s]+))"
	image <- regmatches(inner, regexec(image_pattern, inner, perl = TRUE))[[1]]
	caption <- NA_character_
	if (length(image)) {
		caption <- trimws(gsub("\\s+", " ", image[2]))
		if (!nzchar(caption)) {
			caption <- .text_beside_image(inner)
		}
	}
	list(
		text = trimws(gsub("\\s+", " ", inner)),
		raw = inner,
		image = if (length(image)) (if (nzchar(image[3])) image[3] else image[4]) else NA_character_,
		caption = caption
	)
}

#' A block's text without its images and table borders, such as a figure caption written under the image (internal)
#'
#' In a Word document rendered by Quarto, a figure is a one-cell table holding the image and its caption. Pandoc
#' writes that back as a grid table, and may wrap an image's size attributes over two lines of it.
#' @param inner The block's content.
#' @return The text, with white space collapsed and cut to 120 characters, or `""`.
#' @noRd
.text_beside_image <- function(inner) {
	lines <- .split_lines(inner)
	# Table borders: +----+, +:===:+, and the dashes of simple tables
	lines <- lines[!grepl("^\\s*(\\+[-=:+]+\\+?|:?-{3,}[-: ]*)\\s*$", lines)]
	text <- gsub("|", " ", paste(lines, collapse = " "), fixed = TRUE)
	text <- gsub("!\\[[^]]*\\]\\([^)]*\\)(\\{[^}]*\\})?", " ", text)
	substr(trimws(gsub("\\s+", " ", text)), 1L, 120L)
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
		problem = character(),
		end_token = character(),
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

#' A fingerprint of a block's output (internal)
#'
#' A plot's fingerprint is the hash of its image file, so a changed image is noticed even when the code behind it
#' didn't change. Other output (an inline value, a table) is fingerprinted by its text, with white space collapsed so
#' that a change in line wrapping doesn't count. A table is fingerprinted by its words in sorted order, because Pandoc
#' can reflow the cells of a grid table differently each time it writes it.
#'
#' @param raw The block's content, between its fences.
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
		candidates <- if (.is_absolute_path(image)) {
			image
		} else {
			file.path(base_dir, c(image, file.path("media", basename(image))))
		}
		found <- candidates[file.exists(candidates)]
		if (!length(found)) {
			return(list(hash = NA_character_, note = paste0("image file not found: ", image)))
		}
		return(list(hash = rlang::hash_file(found[[1]]), note = ""))
	}

	lines <- .split_lines(raw)
	# Pipe and grid tables have rows starting | or +. Simple and multiline tables, which Pandoc writes for most tables
	# from Word, have rules of dashes instead, as long as the page is wide, so they change with the page width.
	is_table <- sum(grepl("^\\s*[|+]", lines)) >= 2L || any(grepl("^\\s*-{3,}( +-{3,})*\\s*$", lines))
	if (is_table) {
		words <- strsplit(gsub("[|+=:-]", " ", raw), "\\s+")[[1]]
		words <- sort(words[nzchar(words)])
		return(list(hash = rlang::hash(paste(words, collapse = " ")), note = ""))
	}
	list(hash = rlang::hash(trimws(gsub("\\s+", " ", raw))), note = "")
}

#' Broken draft blocks, one row each (internal)
#'
#' @param lines Character vector, one element per line.
#' @inheritParams .parse_stage
#' @return The `.parse_stage()` rows for broken blocks and stray end fences, with `line` set to where the block starts.
#' @noRd
.broken_blocks <- function(lines, placeholder_prefix) {
	occurrences <- .parse_stage(lines, placeholder_prefix = placeholder_prefix)
	broken <- occurrences[nzchar(occurrences$problem), , drop = FALSE]
	# The start fence is what the writer has to find and fix, so point at it
	broken$line <- ifelse(is.na(broken$block_line), broken$line, broken$block_line)
	broken
}

#' Draft lines from an earlier version that couldn't be converted to fences (internal)
#'
#' `.normalise_placeholders()` turns each `DRAFT_CONTENT_START ... DRAFT_CONTENT_END` block with a marker into fences.
#' What's left has no placeholder to name the fences after: a block with no marker, or a `DRAFT_CONTENT_END` with no
#' start. Each needs fixing by hand, once.
#'
#' @param lines Character vector, one element per line.
#' @inheritParams .parse_stage
#' @return A data frame with `line` and `message`, one row per block or stray end.
#' @noRd
.old_format_lines <- function(lines, placeholder_prefix) {
	txt <- .normalise_placeholders(paste(lines, collapse = "\n"), placeholder_prefix, styling = FALSE)
	matches <- gregexpr("DRAFT_CONTENT_(START|END)", txt)
	words <- regmatches(txt, matches)[[1]]
	line_of <- findInterval(.match_positions(matches), .line_starts(.split_lines(txt)))
	out <- data.frame(line = integer(), message = character(), stringsAsFactors = FALSE)
	open <- FALSE
	for (k in seq_along(words)) {
		if (words[k] == "DRAFT_CONTENT_START") {
			out[nrow(out) + 1L, ] <- list(
				line_of[k],
				paste0(
					"a DRAFT_CONTENT_START block from an earlier version of knittogether has no placeholder in it, so it can't be ",
					"converted. Replace its fences with ", placeholder_prefix, "start_<id> and ", placeholder_prefix, "end_<id>"
				)
			)
			open <- TRUE
		} else if (open) {
			# The end of the block just reported
			open <- FALSE
		} else {
			out[nrow(out) + 1L, ] <- list(
				line_of[k],
				"DRAFT_CONTENT_END from an earlier version of knittogether with no DRAFT_CONTENT_START before it. Delete it"
			)
		}
	}
	out
}

#' Broken draft blocks, as messages for clean_markdown(), diff_drafts() and replace_placeholders() (internal)
#'
#' Lines from an earlier version that couldn't be converted (see `.old_format_lines()`) are included.
#'
#' @param lines Character vector, one element per line.
#' @inheritParams .parse_stage
#' @return A character vector named `"x"`, one cli bullet per broken block (empty if none).
#' @noRd
.draft_problems <- function(lines, placeholder_prefix) {
	broken <- .broken_blocks(lines, placeholder_prefix)
	old <- .old_format_lines(lines, placeholder_prefix)
	fence <- function(side, id) paste0(placeholder_prefix, side, "_", id)

	msgs <- vapply(
		seq_len(nrow(broken)),
		function(i) {
			block <- broken[i, ]
			what <- paste0("the block for ", block$token)
			# Each message says what clearing would do to the writer's text, which is why it matters
			parts <- vapply(
				strsplit(block$problem, "; ", fixed = TRUE)[[1]],
				function(problem) {
					switch(
						problem,
						"start-without-end" = paste0(
							what,
							" has no ",
							fence("end", block$id),
							", so it and everything after it can't be cleared"
						),
						"nested-start" = paste0(
							"another start fence inside ",
							what,
							", before its ",
							fence("end", block$id)
						),
						"mismatched-end" = paste0(
							what,
							" ends with ",
							sub(placeholder_prefix, paste0(placeholder_prefix, "end_"), block$end_token, fixed = TRUE),
							" instead of ",
							fence("end", block$id),
							", so it can't be cleared"
						),
						"end-without-start" = paste0(
							fence("end", block$id),
							" with no ",
							fence("start", block$id),
							" before it"
						),
						problem
					)
				},
				character(1)
			)
			paste0("line ", block$line, ": ", paste(parts, collapse = "; "))
		},
		character(1)
	)

	msgs <- c(msgs, paste0("line ", old$line, ": ", old$message))[order(c(broken$line, old$line))]
	# cli reads braces as code, and the fences are the user's own text
	msgs <- gsub("}", "}}", gsub("{", "{{", msgs, fixed = TRUE), fixed = TRUE)
	names(msgs) <- rep("x", length(msgs))
	msgs
}
