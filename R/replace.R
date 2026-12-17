#' Describe the content for one placeholder
#'
#' @description
#' Says what should go in place of a placeholder, and how. The code in `content` isn't run yet.
#' [replace_placeholders()] writes it into the Markdown, and it runs when Quarto renders the document. Collect
#' everything you define with [placeholder_map()].
#'
#' @param placeholder_id
#'    The part of the placeholder after the prefix. With the default prefix `"placeholder_"`, the ID `"plot"` fills
#'    `placeholder_plot`.
#' @param output_mode
#'    How the content goes in:
#'    * `"inline"` is for a value inside a sentence, heading or table cell. It writes inline R code,
#'      `` `r <content>` ``. Inline code has to fit on one line, so a `{ }` block is written as `{ a; b }`. If your
#'      code can't be written on one line, or contains a backtick, you'll get an error. Work out the value first
#'      and pass that as `content` instead.
#'    * `"chunk"` is for plots, tables or anything longer. It writes a code chunk. The chunk is R unless you set
#'      `chunk_options$engine`. A chunk only runs if its placeholder is on a line of its own, not inside a
#'      sentence, heading or table cell. [replace_placeholders()] warns you if it isn't.
#'    * `"asis"` writes text exactly as you give it. If `content` is a string, that string goes in. If it's code,
#'      the code itself goes in as text. It isn't run.
#' @param content
#'    The code to insert, for example `{ plot(mtcars$wt, mtcars$mpg) }` or `nrow(mtcars)`. You can also pass it in
#'    from a function, or with `!!`, for example inside `lapply()`.
#' @param chunk_options
#'    A named list of chunk options, used when `output_mode = "chunk"`. Any knitr option works, such as
#'    `echo = FALSE` or `fig.width = 7`. Three more options control how the chunk is written:
#'    * `engine`: the chunk language. Defaults to `"r"`.
#'    * `as_child`: if `TRUE`, write the chunk to its own file, `child_<id>.qmd`, and include that file instead.
#'    * `child_dir`: the folder for child files, relative to the Markdown file.
#' @param description
#'    Optional. A short description of the content. It's shown in the [validation_report()], which helps you check
#'    that the right output ended up in the right place.
#'
#' @examples
#' plot <- define_content(
#'   placeholder_id = "plot",
#'   description = "Car weight against fuel economy",
#'   output_mode = "chunk",
#'   content = { plot(mtcars$wt, mtcars$mpg) },
#'   chunk_options = list(echo = FALSE, fig.width = 7)
#' )
#'
#' total <- define_content(
#'   placeholder_id = "total",
#'   output_mode = "inline",
#'   content = nrow(mtcars)
#' )
#'
#' @return A `content_spec` object, to pass to [placeholder_map()].
#' @family content
#' @export
define_content <- function(
	placeholder_id,
	output_mode = c("inline", "chunk", "asis"),
	content,
	chunk_options = list(),
	description = NULL
) {
	output_mode <- match.arg(output_mode)

	if (!is.character(placeholder_id) || length(placeholder_id) != 1L || !.is_valid_id(placeholder_id)) {
		cli::cli_abort(
			c(
				"{.arg placeholder_id} must be a single string of letters, numbers and underscores.",
				"x" = "Got {.val {placeholder_id}}."
			),
			class = "knittogether_error"
		)
	}

	# enexpr() (rather than substitute()) so `content` can be passed through a function or injected with `!!`,
	# for example inside lapply().
	content_expr <- rlang::enexpr(content)
	# Inline content has to be written as one line of R code. Check now, so the error names the placeholder, rather
	# than give a document that won't render.
	if (identical(output_mode, "inline")) {
		one_line <- .flatten_expr(content_expr)
		advice <- c(
			"i" = "Work out the value first, for example in a setup chunk, and use {.code content = my_value}.",
			"i" = "Or use {.code output_mode = \"chunk\"}."
		)
		# Inline code is wrapped in backticks, so a backtick inside it (as in df$`my column`) would end it early
		if (grepl("`", one_line, fixed = TRUE)) {
			cli::cli_abort(
				c(
					"The inline content for {.val {placeholder_id}} contains a backtick, which would end the inline code.",
					advice
				),
				class = "knittogether_error"
			)
		}
		parses <- tryCatch(is.expression(parse(text = one_line, keep.source = FALSE)), error = function(e) FALSE)
		if (!parses) {
			cli::cli_abort(
				c("The inline content for {.val {placeholder_id}} can't be written as one line of R code.", advice),
				class = "knittogether_error"
			)
		}
	}

	structure(
		list(
			description = description,
			placeholder_id = placeholder_id,
			output_mode = output_mode,
			content_expr = content_expr,
			chunk_options = chunk_options
		),
		class = c("content_spec", "list")
	)
}

#' Collect the content for every placeholder
#'
#' @description
#' Combines content made with [define_content()], and any plain values, into the list that
#' [replace_placeholders()] takes as `code_content`.
#'
#' @param specs
#'    A list of objects made with [define_content()].
#' @param scalars
#'    A named list of plain values, each inserted inline. The name is the placeholder ID, so
#'    `list(total = 42)` fills `placeholder_total`. This is quicker than [define_content()], but the value has no
#'    description in the [validation_report()].
#'
#' @examples
#' plot <- define_content(
#'   placeholder_id = "plot",
#'   output_mode = "chunk",
#'   content = { plot(1:10) }
#' )
#' placeholder_map(specs = list(plot), scalars = list(version = "0.1.0"))
#'
#' @return A named list, with one entry per placeholder ID.
#' @family content
#' @export
placeholder_map <- function(specs = list(), scalars = list()) {
	# The name is the placeholder ID, so an unnamed scalar could never be matched to a placeholder
	scalar_ids <- names(scalars) %||% rep("", length(scalars))
	if (any(!nzchar(scalar_ids))) {
		cli::cli_abort("Every element of {.arg scalars} must be named.", class = "knittogether_error")
	}
	# The same rule as define_content(): a name with any other character could never be found as a placeholder
	bad_ids <- scalar_ids[!.is_valid_id(scalar_ids)]
	if (length(bad_ids)) {
		cli::cli_abort(
			c("The names of {.arg scalars} must be letters, numbers and underscores.", "x" = "Can't use {.val {bad_ids}}."),
			class = "knittogether_error"
		)
	}
	if (!all(vapply(specs, inherits, logical(1), "content_spec"))) {
		cli::cli_abort(
			"Every element of {.arg specs} must be made with {.fn define_content}.",
			class = "knittogether_error"
		)
	}

	# define_content() has already checked each ID is a single valid string. An ID given twice would leave it unclear
	# which content was meant, so it's an error rather than a silent "last one wins".
	spec_ids <- vapply(specs, `[[`, "", "placeholder_id")
	in_both <- intersect(spec_ids, scalar_ids)
	if (length(in_both)) {
		cli::cli_abort(
			"Placeholder ID{?s} {.val {in_both}} appear{?s/} in both {.arg specs} and {.arg scalars}.",
			class = "knittogether_error"
		)
	}
	repeated <- unique(spec_ids[duplicated(spec_ids)])
	if (length(repeated)) {
		cli::cli_abort(
			"Placeholder ID{?s} {.val {repeated}} appear{?s/} more than once in {.arg specs}. Each ID must be unique.",
			class = "knittogether_error"
		)
	}

	names(specs) <- spec_ids
	c(specs, scalars)
}

#' Is each string a usable placeholder ID? (internal)
#'
#' Placeholders are found as `<prefix>[A-Za-z0-9_]+`, so an ID with any other character could never be found.
#' @keywords internal
#' @noRd
.is_valid_id <- function(x) {
	grepl("^[A-Za-z0-9_]+$", x)
}

#' Stop unless `code_content` is a list that names each entry's placeholder (internal)
#'
#' An empty list is allowed: there's nothing to fill, but the document is still cleared and checked.
#' @keywords internal
#' @noRd
.check_code_content <- function(code_content, call = rlang::caller_env()) {
	if (!is.list(code_content) || (length(code_content) && is.null(names(code_content)))) {
		cli::cli_abort(
			"{.arg code_content} must be a named list, as made by {.fn placeholder_map}.",
			class = "knittogether_error",
			call = call
		)
	}
	invisible(code_content)
}

#' Write an expression as one line of R code
#'
#' Inline code and chunk options must fit on one line. The obvious way, turning every line break from `deparse()`
#' into a space, goes wrong for `{ }` blocks: their statements are on separate lines, and joining them with a space
#' runs them together. So each `{ }` block is written separately, with `; ` between its statements, and a stand-in
#' name holds its place. Every other line break comes after an operator or a comma, where a space is safe. Then the
#' blocks are put back in place of their stand-ins.
#'
#' @param expr An expression.
#' @return A single string.
#' @keywords internal
#' @noRd
.flatten_expr <- function(expr) {
	blocks <- character()
	swap <- function(e) {
		if (is.call(e) && identical(e[[1]], as.name("{"))) {
			inner <- vapply(as.list(e)[-1], .flatten_expr, character(1))
			blocks[[length(blocks) + 1L]] <<- paste0("{ ", paste(inner, collapse = "; "), " }")
			return(as.name(sprintf("KNITTOGETHER_BLOCK_%d_", length(blocks))))
		}
		if (is.call(e)) {
			for (i in seq_along(e)[-1]) {
				# Empty arguments, as in x[, 1], can't be assigned back and contain no blocks
				if (!is.null(e[[i]]) && !identical(e[[i]], quote(expr = ))) {
					e[[i]] <- swap(e[[i]])
				}
			}
		}
		e
	}
	top <- swap(expr)
	out <- gsub("\\s*\n\\s*", " ", paste(deparse(top, width.cutoff = 500L), collapse = "\n"))
	for (i in rev(seq_along(blocks))) {
		out <- sub(sprintf("KNITTOGETHER_BLOCK_%d_", i), blocks[[i]], out, fixed = TRUE)
	}
	out
}

#' A complete code chunk: header, code and closing fence (internal)
#'
#' Used for chunks in the document and in child files.
#'
#' @param expr The chunk's code.
#' @param label The chunk label.
#' @param chunk_options As in [define_content()].
#' @keywords internal
#' @noRd
.format_chunk_expr <- function(expr, label, chunk_options) {
	# `engine`, `as_child` and `child_dir` tell knittogether how to write the chunk. They aren't knitr options, so
	# they're left out of the header. [[ ]] rather than $, which would partially match the knitr option `engine.opts`.
	engine <- chunk_options[["engine"]] %||% "r"
	knitr_options <- chunk_options[setdiff(names(chunk_options), c("engine", "as_child", "child_dir"))]
	# knitr reads chunk options as R code, such as `TRUE`, `"text"` or `c(6, 4)`, on one line: a header can't span lines
	option_text <- sprintf("%s=%s", names(knitr_options), vapply(knitr_options, .flatten_expr, ""))
	header <- paste(c(paste(engine, label), option_text), collapse = ", ")
	# knitr shows only the last result of a `{ }` block. Written as separate lines, each statement shows its own result,
	# as it would in a normal chunk.
	statements <- if (is.call(expr) && identical(expr[[1]], as.name("{"))) as.list(expr)[-1] else list(expr)
	code <- vapply(statements, deparse1, "", collapse = "\n", width.cutoff = 500L)
	paste0("```{", header, "}\n", paste(code, collapse = "\n"), "\n```")
}

#' Write a chunk to a file of its own, for `as_child = TRUE`
#'
#' @return The file's path relative to the Markdown file, ready for an include.
#'
#' @keywords internal
#' @noRd
.write_child_qmd <- function(parent_md_path, id, expr, chunk_options = list(), child_dir = NULL, overwrite = TRUE) {
	base_dir <- dirname(normalizePath(parent_md_path))
	dir_out <- if (is.null(child_dir)) base_dir else file.path(base_dir, child_dir)
	if (!dir.exists(dir_out)) {
		dir.create(dir_out, recursive = TRUE, showWarnings = FALSE)
	}

	# `code_content` can be built by hand, so its names aren't always checked IDs. The ID is made safe to use in a
	# file name.
	fname <- paste0("child_", gsub("[^A-Za-z0-9_.-]", "_", id), ".qmd")
	path <- file.path(dir_out, fname)

	check_overwrite(path, overwrite)
	child_text <- .format_chunk_expr(expr, id, chunk_options)

	writeLines(child_text, path, useBytes = TRUE)
	if (is.null(child_dir)) basename(path) else file.path(child_dir, basename(path))
}

#' Put a filled placeholder's marker and draft markers around its content (internal)
#'
#' The marker is what lets [clean_markdown()] turn the content back into its placeholder after a round in Word.
#'
#' @param body The content, as written by `.replacement_bodies()`.
#' @param marker The marker, such as `[placeholder_plot]{custom-style="PlaceholderMarker"}`, or `""` for none.
#' @param output_mode `"inline"`, `"chunk"` or `"asis"`.
#' @param draft_markers `c(start, end)` to wrap the content in a draft block, or `NULL` for none.
#' @param alone Whether the placeholder was alone on its line. Decides how an asis draft block is laid out.
#' @keywords internal
#' @noRd
.wrap_replacement <- function(body, marker, output_mode, draft_markers = NULL, alone = TRUE) {
	if (is.null(draft_markers)) {
		if (!nzchar(marker)) {
			return(body)
		}
		# Inline and asis content sits within a line of text, so a line break after it would split the paragraph,
		# heading or table cell. A chunk's marker needs a line of its own after the closing fence.
		sep <- if (output_mode %in% c("inline", "asis")) " " else "\n"
		return(paste(body, marker, sep = sep))
	}
	# In a draft block the marker comes first, because clean_markdown() keeps the first placeholder in a block. Inline
	# values go on one line, so a placeholder in a heading or table cell doesn't break it. So does asis text whose
	# placeholder shares its line with other text. Asis text whose placeholder is alone on its line, such as an include
	# shortcode, gets lines of its own, as a chunk does. Markdown treats a line break in a paragraph as a space, so in a
	# paragraph both forms look the same in Word.
	one_line <- identical(output_mode, "inline") || (identical(output_mode, "asis") && !alone)
	sep <- if (one_line) " " else "\n"
	paste(c(draft_markers[1], if (nzchar(marker)) marker, body, draft_markers[2]), collapse = sep)
}

#' Is each match the only thing on its line, apart from white space? (internal)
#'
#' @param text The whole text, lines joined by `\n`.
#' @param matches One element of `gregexpr()` on `text`: the start of each match, with a `match.length` attribute.
#' @return A logical vector, one element per match.
#' @keywords internal
#' @noRd
.alone_on_line <- function(text, matches) {
	ends <- matches + attr(matches, "match.length") - 1L
	vapply(
		seq_along(matches),
		function(i) {
			before <- substr(text, 1L, matches[i] - 1L)
			after <- substr(text, ends[i] + 1L, nchar(text))
			grepl("(^|\n)[ \t]*$", before) && grepl("^[ \t]*(\n|$)", after)
		},
		logical(1)
	)
}

#' The text to put in place of each occurrence of one placeholder (internal)
#'
#' Code isn't run here: inline content becomes inline R code, chunk content a fenced chunk, and asis content is
#' written as it is.
#'
#' @param content An entry of `code_content`: a `content_spec` or a single plain value.
#' @param id The placeholder ID.
#' @param n_matches How many times the placeholder appears.
#' @param markdown_file,overwrite As in [replace_placeholders()], for child files.
#' @return A list with `mode` (the output mode) and `bodies` (one string per occurrence).
#' @keywords internal
#' @noRd
.replacement_bodies <- function(content, id, n_matches, markdown_file, overwrite) {
	if (!inherits(content, "content_spec")) {
		if (is.atomic(content) && length(content) == 1L) {
			return(list(mode = "inline", bodies = rep(as.character(content), n_matches)))
		}
		cli::cli_abort(
			"The content for {.val {id}} must be a single value or made with {.fn define_content}.",
			class = "knittogether_error",
			call = rlang::caller_env()
		)
	}

	expr <- content$content_expr
	mode <- content$output_mode
	bodies <- switch(
		mode,
		# Inline code must stay on one line, or it breaks the heading, table row or paragraph it sits in
		inline = rep(sprintf("`r %s`", .flatten_expr(expr)), n_matches),
		# A string is the text itself; anything else is code the user wants shown as text, not run
		asis = rep(
			if (is.character(expr) && length(expr) == 1L) expr else deparse1(expr, collapse = "\n", width.cutoff = 500L),
			n_matches
		),
		chunk = if (isTRUE(content$chunk_options[["as_child"]])) {
			# Every copy includes the same child file, so it's written once
			options <- content$chunk_options
			child <- .write_child_qmd(markdown_file, id, expr, options, options[["child_dir"]], overwrite)
			rep(paste0("{{< include ", child, " >}}"), n_matches)
		} else {
			# knitr stops at a repeated chunk label, so a chunk used more than once is labelled plot, plot_2, plot_3, ...
			labels <- if (n_matches > 1L) c(id, paste0(id, "_", seq.int(2L, n_matches))) else id
			vapply(labels, function(label) .format_chunk_expr(expr, label, content$chunk_options), "", USE.NAMES = FALSE)
		},
		cli::cli_abort("Unknown {.arg output_mode}: {.val {mode}}.", class = "knittogether_error")
	)
	list(mode = mode, bodies = bodies)
}

#' Fill placeholders with R content
#'
#' @description
#' Puts the content from `code_content` in place of each placeholder in a Markdown file. A placeholder is
#' `placeholder_prefix` followed by an ID, such as `placeholder_plot`. The code isn't run here. It's written into the
#' Markdown as inline R or a chunk, and runs when Quarto renders the document.
#'
#' Each piece of content gets a marker that names its placeholder (see `marker_mode`). In draft mode it's also
#' wrapped in draft markers. A chunk's draft block looks like this:
#'
#' ```
#' DRAFT_CONTENT_START
#' <marker>
#' <chunk>
#' DRAFT_CONTENT_END
#' ```
#'
#' An inline value's block goes on one line, `DRAFT_CONTENT_START <marker> <value> DRAFT_CONTENT_END`, so it doesn't
#' break the heading or table cell it sits in. So does asis text whose placeholder shares its line with other text.
#' Asis text whose placeholder is alone on its line is laid out like a chunk.
#'
#' When the document comes back from Word, the markers let [clean_markdown()] turn the content back into its
#' placeholder, ready to fill again. `vignette("knittogether")` explains this round trip.
#'
#' A chunk only runs if its placeholder is on a line of its own. If a chunk placeholder shares its line with other
#' text, for example inside a sentence, heading or table cell, you'll get a warning naming the line. The placeholder
#' is still filled, so fix the document and run again.
#'
#' A draft block left by an earlier run that is broken, for example missing its end marker, can't be turned back
#' into its placeholder, so you'll get a warning naming its line, as [check_markers()] would. The file is still
#' filled. A block with no marker isn't counted, because it's kept unchanged (see `draft_mode`). In a round with Word,
#' `clean_markdown(clear_draft = TRUE)` stops on broken blocks before this point.
#'
#' Placeholders are found anywhere in the file, including inside code chunks and inline code.
#'
#' @param markdown_file
#'    Path to the Markdown file to fill.
#' @param placeholder_prefix
#'    The text every placeholder starts with, matched exactly. A placeholder is this prefix followed by its ID, so
#'    the default `"placeholder_"` and the ID `plot` give `placeholder_plot`. Pick a prefix that won't turn up by
#'    accident in normal writing, such as `"knit_"` or `"xyz_"`, and use the same one in every function that asks
#'    for it. Defaults to `"placeholder_"`.
#' @param code_content
#'    The content for each placeholder, as made by [placeholder_map()].
#' @param draft_mode
#'    Logical. If `TRUE` (the default), wrap each piece of content in draft markers. Keep this on while the document
#'    is still going back and forth with Word. If `FALSE`, no draft markers are written, so you can make the final
#'    version straight from a draft.
#'
#'    Either way, draft blocks left in the file by an earlier run are turned back into their placeholders and filled
#'    again. Running twice refreshes the content rather than putting one block inside another. A block whose
#'    placeholder isn't in `code_content` is left as a plain placeholder. A block with no marker is left unchanged.
#' @param draft_mode_prefix,draft_mode_suffix
#'    The lines that start and end a draft block. Defaults to `"DRAFT_CONTENT_START"` and `"DRAFT_CONTENT_END"`.
#'    Avoid `--`, which Word turns into a dash.
#' @param validation_path
#'    Folder for a [validation_report()] that compares the Markdown before and after filling. It lists which
#'    placeholders were filled, which have no content defined, which content has no placeholder, and whose code has
#'    changed since the last report. Defaults to `NULL`, which writes no report. [run_workflow()] makes a fuller
#'    report in its round folder, covering every step from the writer's file to the rendered document.
#' @param marker_mode
#'    How the marker naming each placeholder is written:
#'    * `"hidden"` (the default) uses the `placeholder_style_hidden` style, which can be set to hidden text in Word.
#'    * `"show"` uses the `placeholder_style_visible` style.
#'    * `"off"` writes no marker. Use this only for the final version, with `draft_mode = FALSE`. Nothing is left to
#'      show where the content came from, so it can't be refreshed after another round in Word. You'll get a warning
#'      if you use it with `draft_mode = TRUE`.
#'
#'    In HTML output, [hide_markers_css()] hides the markers.
#' @param placeholder_style_hidden,placeholder_style_visible
#'    Names of the Word character styles used for markers. Defaults to `"PlaceholderMarker"` and
#'    `"PlaceholderMarkerVisible"`. The package includes a Word document with both styles set up:
#'    `system.file("extdata", "PlaceholderMarker_example.docx", package = "knittogether")`.
#' @param log_file,html_file
#'    File names for the CSV and HTML versions of the report, written inside `validation_path`. Set either to `NULL`
#'    to skip it. Defaults to `"report.csv"` and `"report.html"`, the names [validation_report()] uses.
#' @param output_file_ext
#'    Extension for the output file when `output_file` isn't given. Defaults to `"md"`. Use `"qmd"` if Quarto
#'    complains about executable code in a `.md` file.
#' @param output_file
#'    Where to write the result, leaving the input file unchanged. Defaults to `NULL`, which writes beside
#'    `markdown_file` with the same name and the extension `output_file_ext`. With the default `"md"`, that writes
#'    over `markdown_file`.
#' @param overwrite
#'    Logical. If `FALSE`, stop rather than write over an existing file. Defaults to `TRUE`. Use [timestamped_path()]
#'    to keep earlier versions.
#'
#' @examples
#' \dontrun{
#' plot <- define_content(
#'   placeholder_id = "plot",
#'   description = "Car weight against fuel economy",
#'   output_mode = "chunk",
#'   content = { plot(mtcars$wt, mtcars$mpg) },
#'   chunk_options = list(echo = FALSE)
#' )
#'
#' # While the document is still a draft
#' replace_placeholders(
#'   markdown_file = "draft.md",
#'   placeholder_prefix = "placeholder_",
#'   code_content = placeholder_map(specs = list(plot)),
#'   validation_path = "validation"
#' )
#'
#' # The final version
#' replace_placeholders(
#'   markdown_file = "draft.md",
#'   placeholder_prefix = "placeholder_",
#'   code_content = placeholder_map(specs = list(plot)),
#'   draft_mode = FALSE,
#'   marker_mode = "off"
#' )
#' }
#'
#' @return The filled Markdown, invisibly, as a character vector with one element per line.
#' @seealso [define_content()], [placeholder_map()], [clean_markdown()]
#' @family workflow
#' @export
replace_placeholders <- function(
	markdown_file,
	placeholder_prefix = "placeholder_",
	code_content = list(),
	draft_mode = TRUE,
	draft_mode_prefix = "DRAFT_CONTENT_START",
	draft_mode_suffix = "DRAFT_CONTENT_END",
	validation_path = NULL,
	marker_mode = c("hidden", "show", "off"),
	placeholder_style_hidden = "PlaceholderMarker",
	placeholder_style_visible = "PlaceholderMarkerVisible",
	log_file = "report.csv",
	html_file = "report.html",
	output_file_ext = "md",
	output_file = NULL,
	overwrite = TRUE
) {
	marker_mode <- match.arg(marker_mode)

	.check_file(markdown_file)
	# A draft block without a marker can't be turned back into its placeholder
	if (isTRUE(draft_mode) && identical(marker_mode, "off")) {
		cli::cli_warn(
			c(
				"!" = "{.code draft_mode = TRUE} with {.code marker_mode = \"off\"} writes draft blocks with no marker.",
				"i" = "{.code clean_markdown(clear_draft = TRUE)} can't tell which placeholder such a block came from, so it removes the content.",
				">" = "Use {.code marker_mode = \"hidden\"} while the document is a draft, and {.code \"off\"} only with {.code draft_mode = FALSE}."
			),
			class = "knittogether_marker_off"
		)
	}
	.check_code_content(code_content)

	# Draft blocks already in the file, from an earlier run, are reduced to their placeholders first. Otherwise the
	# marker inside an old block would be filled again, nesting a new block inside it. This is the clearing that
	# clean_markdown(clear_draft = TRUE) does, except that a block with no marker is kept: there's no telling which
	# placeholder it came from.
	lines <- readLines(markdown_file, warn = FALSE)
	# A broken block can't be cleared, so it's left as it is: the marker inside it isn't filled (see below).
	# clean_markdown(clear_draft = TRUE) stops on these. Here the rest of the file is still filled, as nothing is
	# lost, but the user is told where to look.
	# A block with no marker is kept as it is (see below), so it's not a problem here
	problems <- .draft_problems(
		lines,
		placeholder_prefix,
		draft_mode_prefix,
		draft_mode_suffix,
		ignore = "no-placeholder"
	)
	if (length(problems)) {
		cli::cli_warn(
			c(
				"Found {length(problems)} broken draft block{?s} in {.file {markdown_file}}, which couldn't be cleared before filling:",
				problems,
				"i" = "Fix {cli::qty(length(problems))}{?it/them} in the Word document or the Markdown, then fill again. {.fn check_markers} lists the same problems."
			),
			class = "knittogether_broken_block"
		)
	}
	lines <- .clear_draft_stream(lines, draft_mode_prefix, draft_mode_suffix, placeholder_prefix, keep_unmarked = TRUE)
	text <- paste(lines, collapse = "\n")

	# Check the output can be written before anything (such as a child file) is written
	output_path <- .filled_path(markdown_file, output_file, output_file_ext)
	check_overwrite(output_path, overwrite)

	# The text before filling, for the validation report
	unfilled <- text

	# Fill each placeholder in turn. Longest IDs first, and each placeholder is matched as a whole word, so that
	# `placeholder_plot` is never found inside `placeholder_plot_2`.
	ids <- names(code_content)
	ids <- ids[order(-nchar(ids))]

	# Draft markers are only written while the document is still going back to the writer
	draft_markers <- if (isTRUE(draft_mode)) c(draft_mode_prefix, draft_mode_suffix)

	for (id in ids) {
		content <- code_content[[id]]
		placeholder <- paste0(placeholder_prefix, id)
		# A marker, [placeholder_x]{custom-style="..."}, is never filled. Markers left in the text belong to broken
		# draft blocks, and filling one would nest a new block inside the old marker.
		not_marker <- paste0("(?!(?<=\\[)", .regex_escape(placeholder), "\\]\\{custom-style=)")
		matches <- gregexpr(paste0(not_marker, .placeholder_pattern(placeholder, exact = TRUE)), text, perl = TRUE)
		n_matches <- sum(matches[[1]] > 0)
		if (!n_matches) {
			next
		}

		# A chunk placeholder inside a sentence, heading or table cell would give a chunk that never runs. Warn now,
		# while the line can still be named, rather than leave the user puzzled by missing output after rendering.
		if (inherits(content, "content_spec") && identical(content$output_mode, "chunk")) {
			misplaced <- .chunk_placement_problems(.split_lines(text), placeholder)
			if (nrow(misplaced)) {
				places <- sprintf("line %d (%s)", misplaced$line, misplaced$where)
				cli::cli_warn(
					c(
						"!" = "{.val {placeholder}} is filled with a code chunk, but it shares its line with other text at {places}.",
						"i" = "knitr only runs a chunk that starts on a line of its own, so this chunk won't run.",
						">" = "Put the placeholder on a line of its own in the document, or use {.code output_mode = \"inline\"}."
					),
					class = "knittogether_chunk_placement"
				)
			}
		}

		filled <- .replacement_bodies(content, id, n_matches, markdown_file, overwrite)
		# The marker names the placeholder, so clean_markdown() can put it back after a round in Word. Its Word character
		# style is what lets it be hidden in Word or shown.
		style <- if (identical(marker_mode, "show")) placeholder_style_visible else placeholder_style_hidden
		marker <- if (identical(marker_mode, "off")) "" else sprintf("[%s]{custom-style=\"%s\"}", placeholder, style)
		replacements <- mapply(
			.wrap_replacement,
			filled$bodies,
			alone = .alone_on_line(text, matches[[1]]),
			MoreArgs = list(marker = marker, output_mode = filled$mode, draft_markers = draft_markers),
			USE.NAMES = FALSE
		)

		# regmatches<- inserts text literally, so backslashes in the content need no escaping
		regmatches(text, matches) <- list(replacements)
	}

	final <- .split_lines(text)
	writeLines(final, output_path, useBytes = TRUE)

	# The report compares the text before and after filling, so it can say which placeholders were filled
	if (!is.null(validation_path)) {
		unfilled_file <- tempfile(fileext = ".md")
		on.exit(unlink(unfilled_file), add = TRUE)
		writeLines(.split_lines(unfilled), unfilled_file, useBytes = TRUE)
		validation_report(
			code_content = code_content,
			cleaned = unfilled_file,
			filled = output_path,
			output_dir = validation_path,
			csv_file = log_file,
			html_file = html_file,
			placeholder_prefix = placeholder_prefix,
			draft_mode_prefix = draft_mode_prefix,
			draft_mode_suffix = draft_mode_suffix
		)
	}

	invisible(final)
}
