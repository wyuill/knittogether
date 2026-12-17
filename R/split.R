#' Split a long Markdown file into pages
#'
#' @description
#' Cuts a Markdown file at each line that matches `split_pattern`, by default each level 1 heading, and writes each
#' section as a page in its own folder. Use it to turn a report written in Word into a multi-page Quarto website,
#' where the first page is the report's landing page and each chapter is a page in the side navigation.
#'
#' Run it on the filled file from [run_workflow()] or [replace_placeholders()], so placeholders are filled once for
#' the whole report. The writer keeps editing one Word document, and you split it again each round.
#'
#' Lines inside code chunks and YAML front matter are never split points, so a `# comment` in an R chunk is safe.
#'
#' With `qmd = "separate"` or `"embed"`, each section's heading becomes the page `title` in its YAML, with an
#' `order` so the pages stay in sequence, and is removed from the body. Quarto's automatic side navigation
#' (`contents: <folder>` in `_quarto.yml`) lists the pages in that order.
#'
#' Moving sections into separate folders breaks anything that points from one section to another, or to a file
#' beside the document. `split_markdown()` fixes these:
#' * **Footnotes.** Pandoc writes every footnote at the end of the document. Each one is moved to the page that
#'   refers to it, or copied to each page if more than one does.
#' * **Paths** (when `qmd` is `"separate"` or `"embed"`). Relative paths to images, linked files and
#'   `{{< include >}}` files are rewritten so they work from each page's folder. A path is changed only if it
#'   points to a file that exists beside the source file. Turn this off with `rewrite_includes = FALSE` or
#'   `rewrite_paths = FALSE` if your paths already start from the project root.
#' * **Links between pages** (when `qmd` is `"separate"` or `"embed"`). A link to a heading or bookmark on another
#'   page, such as a Word cross-reference, is pointed at that page. Links whose target can't be found are left
#'   alone and listed in a message.
#'
#' When Quarto renders the site, each page runs in its own R session. So filled code chunks need their data loaded
#' on every page. Give `setup` a file that does this, and it's added to the top of each page.
#'
#' When `output_dir` is one folder, `split_markdown()` lists the page folders it made in a file called
#' `.knittogether-split` inside it. If a later run no longer makes one of them, because a heading was renamed or
#' removed, the files `split_markdown()` wrote there are deleted. Otherwise the old page would stay in the site's
#' navigation. Any other files in that folder are left alone, with a warning.
#'
#' @param markdown_file
#'   Path to the Markdown file to split.
#' @param output_dir
#'   Where to write the pages. Usually one folder: the landing page goes in it, and each other section gets a folder
#'   inside it, named after its heading. `NULL` (the default) does the same in the working directory. Or give one
#'   folder per page, landing page first.
#' @param split_pattern
#'   A regular expression matching the lines to split at. Defaults to `"^# "`, level 1 headings.
#' @param qmd
#'   What to write for each page:
#'   * `"none"` (the default) writes `output.md` and keeps the heading.
#'   * `"separate"` writes `output.md` and an `index.qmd` that includes it.
#'   * `"embed"` writes only an `index.qmd`, with the page's Markdown in it.
#' @param landing
#'   Which part of the document becomes the landing page, written to the top of `output_dir` rather than a folder
#'   of its own:
#'   * `"first"` (the default): the first section, for example the summary. Its title is the `title` from the
#'     document's YAML front matter if it has one, otherwise its heading. Anything before the first split point is
#'     put at the top of it.
#'   * `"preamble"`: everything before the first split point. Its title is the YAML `title`, otherwise its first
#'     heading. Every section then gets a folder.
#'   * `"none"`: no landing page. Every section gets a folder, and anything before the first split point is saved to
#'     `split_preamble.md` beside the input file.
#'
#'   With `"first"` or `"preamble"`, other fields in the document's YAML front matter go into the landing page's
#'   YAML. For options every page needs, such as `bibliography`, use a `_metadata.yml` file in `output_dir`.
#' @param setup
#'   Optional path to a file that loads packages and data for every page: an `.R` script, which each page runs with
#'   `source()` in a hidden chunk, or a `.qmd` or `.md` file, which each page includes. Needs `qmd` to be
#'   `"separate"` or `"embed"`.
#' @param rewrite_includes
#'   Logical. If `TRUE` (the default), rewrite relative `{{< include >}}` paths so they still work from each page's
#'   folder. Applies when `qmd` is `"separate"` or `"embed"`.
#' @param rewrite_paths
#'   Logical. If `TRUE` (the default), rewrite relative paths to images and linked files the same way. Applies when
#'   `qmd` is `"separate"` or `"embed"`.
#' @param rewrite_links
#'   Logical. If `TRUE` (the default), point links to headings and bookmarks on other pages at those pages. Applies
#'   when `qmd` is `"separate"` or `"embed"`.
#' @param overwrite
#'   Logical. If `FALSE`, stop before writing anything if one of the files would write over an existing file.
#'   Defaults to `TRUE`. Either way, the files written for a page that this run no longer makes are removed, as
#'   described above: they were made by `split_markdown()`, and leaving them would keep the old page in the site.
#'
#' @return A character vector of paths to the page files, landing page first. With `landing = "none"`, if there was
#'   content before the first split point, the path to `split_preamble.md` comes first.
#'
#' @examples
#' \dontrun{
#' # Fill the report, then split it into a website section
#' run_workflow(input_file = "report.docx", markdown_file = "report.md", code_content = content)
#' split_markdown(
#'   "report.md",
#'   output_dir = "reports/my-report",
#'   qmd = "separate",
#'   setup = "R/setup.R"
#' )
#' }
#' @family long documents
#' @export
split_markdown <- function(
	markdown_file,
	output_dir = NULL,
	split_pattern = "^# ",
	qmd = c("none", "separate", "embed"),
	landing = c("first", "preamble", "none"),
	setup = NULL,
	rewrite_includes = TRUE,
	rewrite_paths = TRUE,
	rewrite_links = TRUE,
	overwrite = TRUE
) {
	qmd <- match.arg(qmd)
	landing <- match.arg(landing)

	.check_file(markdown_file)
	if (!is.null(setup)) {
		.check_setup(setup, qmd)
	}
	lines <- readLines(markdown_file, warn = FALSE)
	source_dir <- dirname(markdown_file)

	# Step 1: find the split points. A `# comment` in an R chunk or a YAML line matches "^# " too, but splitting there
	# would cut a chunk in half.
	split_at <- which(grepl(split_pattern, lines) & !.code_or_yaml_lines(lines))
	if (length(split_at) == 0) {
		cli::cli_abort(
			"No lines in {.file {markdown_file}} match {.arg split_pattern} {.val {split_pattern}}.",
			class = "knittogether_error"
		)
	}

	# Step 2: one page per section. Content before the first split point (for example YAML front matter) is part of
	# no section, so it goes on the landing page, or into a file of its own when there's no landing page.
	preamble_lines <- lines[seq_len(split_at[1] - 1L)]
	pages <- .section_pages(lines, split_at, qmd)
	pages <- .add_landing_page(pages, landing, preamble_lines, qmd, markdown_file)
	has_landing <- landing != "none"

	# Step 3: where each page goes. Folders are named after headings; the landing page lives in output_dir itself, so
	# it needs no folder name.
	slugs <- .unique_slugs(vapply(if (has_landing) pages[-1] else pages, `[[`, "", "slug_from"))
	page_dirs <- .page_dirs(output_dir, slugs, has_landing, length(pages))
	page_files <- file.path(page_dirs, if (qmd == "embed") "index.qmd" else "output.md")
	qmd_files <- if (qmd == "separate") file.path(page_dirs, "index.qmd") else character()
	# The preamble may hold the writer's text, so with no landing page to put it on it's kept beside the input
	preamble_path <- if (!has_landing && any(nzchar(trimws(preamble_lines)))) file.path(source_dir, "split_preamble.md")

	# Check every file before writing any, so a stop doesn't leave half a site
	for (path in c(preamble_path, page_files, qmd_files)) {
		check_overwrite(path, overwrite)
	}

	# Step 4: repair what moving sections into folders breaks.
	# Pandoc writes every footnote at the end of the document, which would leave them all on the last page.
	bodies <- .move_footnotes(lapply(pages, `[[`, "body"))
	# Relative paths and links between sections were written for one file beside the source. With qmd = "none" the
	# user arranges the files themselves, so they're left as they were.
	if (qmd != "none") {
		bodies <- lapply(seq_along(bodies), function(i) {
			.rewrite_relative_paths(
				bodies[[i]],
				prefix = .relative_path(page_dirs[i], source_dir),
				source_dir = source_dir,
				includes = isTRUE(rewrite_includes),
				paths = isTRUE(rewrite_paths)
			)
		})
		if (isTRUE(rewrite_links)) {
			bodies <- .rewrite_page_links(bodies, lines, pages, page_dirs)
		}
	}

	# Step 5: write the files
	if (!is.null(preamble_path)) {
		writeLines(preamble_lines, preamble_path)
		cli::cli_inform("Content before the first split point was saved to {.file {preamble_path}} rather than dropped.")
	}
	.write_pages(pages, bodies, page_dirs, page_files, qmd_files, qmd, setup)

	# A renamed or removed heading leaves its old folder behind, still listed in the site's navigation. The manifest
	# records the folders made, so the next run can remove ones it no longer makes. It's only kept for one output
	# folder holding all the pages: with a folder per page given by the user, there's no one place to look.
	if (!is.null(output_dir) && length(output_dir) == 1) {
		.update_split_manifest(output_dir, slugs)
	}

	c(preamble_path, page_files)
}

# Helpers: pages ----

#' One page for each section between split points (internal)
#'
#' Each page records the lines of the original document it covers (`from`, `to`) and the line of the heading that
#' became its title (`top_line`), so that links to anchors can later be pointed at the right page, and at the page
#' itself rather than a `#fragment` when the anchor is its title.
#'
#' @keywords internal
#' @noRd
.section_pages <- function(lines, split_at, qmd) {
	ends <- c(split_at[-1] - 1L, length(lines))
	lapply(seq_along(split_at), function(i) {
		start <- split_at[i]
		title <- .heading_text(lines[start])
		list(
			title = title,
			slug_from = .heading_plain(title),
			# The heading becomes the page's YAML title, so it's dropped from the body to avoid showing it twice.
			# With qmd = "none" there's no YAML, so it stays.
			body = if (qmd == "none") lines[start:ends[i]] else lines[.seq2(start + 1L, ends[i])],
			from = start,
			to = ends[i],
			top_line = start,
			yaml = NULL
		)
	})
}

#' Make the first section, or the text before it, the landing page (internal)
#'
#' @keywords internal
#' @noRd
.add_landing_page <- function(pages, landing, preamble_lines, qmd, markdown_file) {
	if (identical(landing, "none")) {
		return(pages)
	}
	front <- .split_front_matter(preamble_lines)
	# split_markdown() writes its own title and order for every page. YAML doesn't allow a key twice, so the
	# document's own are dropped
	extra_yaml <- .yaml_without(front$yaml, c("title", "order"))

	if (identical(landing, "first")) {
		first <- pages[[1]]
		first$title <- .yaml_title(front$yaml) %||% first$title
		first$body <- if (qmd == "none") {
			c(preamble_lines, first$body)
		} else {
			.join_blocks(.trim_blank(front$body), .trim_blank(first$body))
		}
		first$from <- 1L
		first$yaml <- extra_yaml
		pages[[1]] <- first
		return(pages)
	}

	# landing = "preamble": the text before the first split point becomes a page of its own. Front matter alone would
	# give an empty page.
	if (!any(nzchar(trimws(front$body)))) {
		cli::cli_abort(
			c(
				"{.code landing = \"preamble\"} needs content before the first split point, and {.file {markdown_file}} has none.",
				"i" = "Use {.code landing = \"first\"} to make the first section the landing page."
			),
			class = "knittogether_error",
			call = rlang::caller_env()
		)
	}
	title <- .yaml_title(front$yaml)
	top_line <- NA_integer_
	body <- front$body
	first_heading <- which(.is_heading_line(body))[1]
	if (is.null(title) && !is.na(first_heading)) {
		title <- .heading_text(body[first_heading])
		# The heading's line in the original document, for links that point at it
		top_line <- length(preamble_lines) - length(front$body) + first_heading
		if (qmd != "none") body <- body[-first_heading]
	}
	title <- title %||% tools::file_path_sans_ext(basename(markdown_file))
	landing_page <- list(
		title = title,
		slug_from = title,
		body = if (qmd == "none") preamble_lines else .trim_blank(body),
		from = 1L,
		to = length(preamble_lines),
		top_line = top_line,
		yaml = extra_yaml
	)
	c(list(landing_page), pages)
}

#' The folder for each page (internal)
#'
#' @keywords internal
#' @noRd
.page_dirs <- function(output_dir, slugs, has_landing, n_pages) {
	if (length(output_dir) > 1) {
		if (length(output_dir) != n_pages) {
			cli::cli_abort(
				"{.arg output_dir} has {length(output_dir)} folders but the file has {n_pages} pages.",
				class = "knittogether_error",
				call = rlang::caller_env()
			)
		}
		return(output_dir)
	}
	sub_dirs <- if (is.null(output_dir)) slugs else file.path(output_dir, slugs)
	if (has_landing) c(output_dir %||% ".", sub_dirs) else sub_dirs
}

#' Point links to headings and bookmarks at the page they ended up on (internal)
#'
#' @return `bodies`, with links rewritten.
#' @keywords internal
#' @noRd
.rewrite_page_links <- function(bodies, lines, pages, page_dirs) {
	anchors <- .document_anchors(lines)
	anchors$page <- .page_of_line(anchors$line, pages)
	# A link to the heading that became a page's title should open that page. The heading itself is now in the YAML,
	# so a #fragment pointing at it would lead nowhere
	anchors$top <- vapply(
		seq_len(nrow(anchors)),
		function(k) {
			page <- anchors$page[k]
			!is.na(page) && identical(anchors$line[k], pages[[page]]$top_line)
		},
		logical(1)
	)
	# Pandoc links to the first of two identical ids, so the later ones can't be reached
	anchors <- anchors[!is.na(anchors$page) & !duplicated(anchors$id), , drop = FALSE]

	rewritten <- lapply(seq_along(bodies), function(i) .rewrite_anchor_links(bodies[[i]], i, anchors, page_dirs))
	unresolved <- unique(unlist(lapply(rewritten, `[[`, "unresolved")))
	if (length(unresolved)) {
		cli::cli_inform(c(
			"i" = "{length(unresolved)} link{?s} point{?s/} to an anchor that isn't in the document, so {?it was/they were} left as {?it is/they are}: {.val {paste0('#', unresolved)}}."
		))
	}
	lapply(rewritten, `[[`, "lines")
}

#' Write each page's Markdown and, if asked, its Quarto file (internal)
#'
#' @keywords internal
#' @noRd
.write_pages <- function(pages, bodies, page_dirs, page_files, qmd_files, qmd, setup) {
	for (i in seq_along(pages)) {
		dir.create(page_dirs[i], recursive = TRUE, showWarnings = FALSE)
		# `order` keeps Quarto's automatic side navigation in document order rather than alphabetical
		yaml <- c(
			"---",
			paste0("title: ", .yaml_string(pages[[i]]$title)),
			paste0("order: ", i),
			pages[[i]]$yaml,
			"---",
			""
		)
		# Quarto renders each page in its own R session, so every page needs the setup, not just the first
		setup_lines <- if (is.null(setup)) character() else c(.setup_lines(setup, page_dirs[i]), "")

		if (qmd == "embed") {
			writeLines(c(yaml, setup_lines, bodies[[i]]), page_files[i])
		} else {
			writeLines(bodies[[i]], page_files[i])
			if (qmd == "separate") {
				writeLines(c(yaml, setup_lines, "{{< include output.md >}}"), qmd_files[i])
			}
		}
	}
	invisible(page_files)
}

# Helpers: structure ----

#' Integer sequence that is empty when `to < from` (internal)
#' @keywords internal
#' @noRd
.seq2 <- function(from, to) {
	if (to < from) integer() else seq.int(from, to)
}

#' Drop blank lines at the start and end (internal)
#' @keywords internal
#' @noRd
.trim_blank <- function(x) {
	keep <- which(nzchar(trimws(x)))
	if (!length(keep)) {
		return(character())
	}
	x[keep[1]:keep[length(keep)]]
}

#' Join blocks of lines with one blank line between non-empty blocks (internal)
#' @keywords internal
#' @noRd
.join_blocks <- function(...) {
	blocks <- Filter(length, list(...))
	if (!length(blocks)) {
		return(character())
	}
	out <- blocks[[1]]
	for (b in blocks[-1]) {
		out <- c(out, "", b)
	}
	out
}

#' Separate YAML front matter from the rest (internal)
#'
#' @return A list with `yaml` (the lines between the `---` fences, or `NULL`) and `body` (the other lines).
#' @keywords internal
#' @noRd
.split_front_matter <- function(lines) {
	end <- .front_matter_end(lines)
	if (is.na(end)) {
		return(list(yaml = NULL, body = lines))
	}
	list(yaml = lines[.seq2(2L, end - 1L)], body = lines[.seq2(end + 1L, length(lines))])
}

#' The `title` from YAML front matter lines (internal)
#'
#' Reads a top-level `title:` written on one line, quoted or not. Returns `NULL` if there is none, or if it is a
#' block scalar (`|` or `>`).
#' @keywords internal
#' @noRd
.yaml_title <- function(yaml) {
	hit <- grep("^title:", yaml, value = TRUE)
	if (!length(hit)) {
		return(NULL)
	}
	val <- trimws(sub("^title:", "", hit[1]))
	if (!nzchar(val) || grepl("^[|>]", val)) {
		return(NULL)
	}
	if (grepl('^".*"$', val)) {
		val <- substr(val, 2, nchar(val) - 1)
		val <- gsub('\\\\(["\\\\])', "\\1", val)
	} else if (grepl("^'.*'$", val)) {
		val <- gsub("''", "'", substr(val, 2, nchar(val) - 1), fixed = TRUE)
	}
	val
}

#' YAML front matter lines without some top-level fields (internal)
#'
#' Drops the named fields when written on one line. Returns `NULL` for no YAML.
#' @keywords internal
#' @noRd
.yaml_without <- function(yaml, fields) {
	if (is.null(yaml)) {
		return(NULL)
	}
	drop <- grepl(paste0("^(", paste(fields, collapse = "|"), "):"), yaml)
	out <- yaml[!drop]
	if (length(out)) out else NULL
}

#' A heading's text, without the hashes, attributes or empty bookmark spans (internal)
#'
#' Inline formatting is kept, as it's allowed in a YAML title.
#' @keywords internal
#' @noRd
.heading_text <- function(x) {
	x <- sub("^#+[ \t]*", "", x)
	x <- sub("[ \t]*\\{[^{}]*\\}[ \t]*$", "", x)
	x <- sub("[ \t]+#+[ \t]*$", "", x)
	x <- gsub("\\[\\]\\{[^}]*\\}", "", x)
	trimws(x)
}

#' A heading's plain text, as Pandoc sees it when making an identifier (internal)
#'
#' Removes Markdown formatting, keeping the text of links, spans and image alt text, and dropping footnote
#' references, raw HTML and empty bookmark spans.
#' @keywords internal
#' @noRd
.heading_plain <- function(x) {
	x <- gsub("\\[\\^[^]]+\\]", "", x)
	x <- gsub("\\[\\]\\{[^}]*\\}", "", x)
	x <- gsub("!?\\[([^]]*)\\]\\([^)]*\\)(\\{[^}]*\\})?", "\\1", x)
	x <- gsub("\\[([^]]*)\\]\\{[^}]*\\}", "\\1", x)
	x <- gsub("<[^>]+>", "", x)
	x <- gsub("`+", "", x)
	x <- gsub("\\*+|~~|\\^", "", x)
	x <- gsub("(?<![[:alnum:]])_+|_+(?![[:alnum:]])", "", x, perl = TRUE)
	x <- gsub("\\\\(.)", "\\1", x)
	trimws(x)
}

#' Folder names from heading text, made unique (internal)
#' @keywords internal
#' @noRd
.unique_slugs <- function(x) {
	slugs <- gsub("[^a-z0-9]+", "-", tolower(x))
	slugs <- gsub("(^-|-$)", "", slugs)
	slugs[!nzchar(slugs)] <- "section"
	# Two sections with the same heading would otherwise write into the same folder. A numbered name is checked against
	# every name so far, since a heading such as "Methods 2" can already have taken "methods-2".
	out <- character()
	for (slug in slugs) {
		name <- slug
		n <- 1L
		while (name %in% out) {
			n <- n + 1L
			name <- paste0(slug, "-", n)
		}
		out <- c(out, name)
	}
	out
}

#' Which page each original line belongs to (internal)
#' @keywords internal
#' @noRd
.page_of_line <- function(line, pages) {
	from <- vapply(pages, `[[`, integer(1), "from")
	to <- vapply(pages, `[[`, integer(1), "to")
	vapply(
		line,
		function(l) {
			hit <- which(from <= l & to >= l)
			if (length(hit)) hit[1] else NA_integer_
		},
		integer(1)
	)
}

# Helpers: footnotes ----

#' Move footnote definitions to the pages that refer to them (internal)
#'
#' Pandoc writes every footnote definition at the end of the document. Each definition (its first line
#' `[^id]: ...` and the indented or blank lines after it) is removed from its page and added to the end of every
#' page that refers to `[^id]`. A definition that no page refers to stays on its own page.
#'
#' @param bodies List of character vectors, one per page.
#' @return The list with definitions moved.
#' @keywords internal
#' @noRd
.move_footnotes <- function(bodies) {
	pages <- lapply(bodies, .take_footnotes)

	# The first definition of an id wins, as in Pandoc, and remembers its page in case nothing refers to it
	definitions <- list()
	defined_on <- integer()
	for (page in seq_along(pages)) {
		new_ids <- setdiff(names(pages[[page]]$definitions), names(definitions))
		definitions[new_ids] <- pages[[page]]$definitions[new_ids]
		defined_on[new_ids] <- page
	}
	if (!length(definitions)) {
		return(bodies)
	}

	referenced_anywhere <- unique(unlist(lapply(pages, `[[`, "references")))
	lapply(seq_along(pages), function(page) {
		# A footnote no page refers to stays where it was rather than being lost
		unreferenced_here <- setdiff(names(defined_on)[defined_on == page], referenced_anywhere)
		ids <- c(intersect(pages[[page]]$references, names(definitions)), unreferenced_here)
		body <- pages[[page]]$body
		if (!length(ids)) {
			return(body)
		}
		.join_blocks(.trim_blank(body), do.call(.join_blocks, unname(definitions[ids])))
	})
}

#' Take the footnote definitions out of one page (internal)
#'
#' A definition is its first line, `[^id]: ...`, and the indented or blank lines after it, which Pandoc writes for a
#' footnote with more than one paragraph.
#'
#' @return A list with `body` (the page without its definitions), `definitions` (a named list of their lines) and
#'   `references` (the ids the page refers to).
#' @keywords internal
#' @noRd
.take_footnotes <- function(lines) {
	definition_pattern <- "^ {0,3}\\[\\^([^]\\s]+)\\]:"
	# A `[^1]:` line inside a code chunk is code that happens to look like a footnote
	code <- .code_or_yaml_lines(lines)
	in_definition <- logical(length(lines))
	definitions <- list()
	starts <- which(!code & grepl(definition_pattern, lines, perl = TRUE))
	for (start in starts) {
		if (in_definition[start]) {
			next
		}
		end <- start
		while (end < length(lines) && (!nzchar(trimws(lines[end + 1L])) || grepl("^(    |\t)", lines[end + 1L]))) {
			end <- end + 1L
		}
		id <- sub(paste0(definition_pattern, ".*"), "\\1", lines[start], perl = TRUE)
		if (is.null(definitions[[id]])) {
			definitions[[id]] <- .trim_blank(lines[start:end])
		}
		in_definition[start:end] <- TRUE
	}

	body <- lines[!in_definition]
	prose <- body[!.code_or_yaml_lines(body)]
	found <- unlist(regmatches(prose, gregexpr("\\[\\^([^]\\s]+)\\]", prose, perl = TRUE)))
	list(body = body, definitions = definitions, references = unique(gsub("^\\[\\^|\\]$", "", found)))
}

# Helpers: paths ----

#' Rewrite relative paths for a file moved to another folder (internal)
#'
#' Puts `prefix` in front of each relative path in `{{< include ... >}}` (when `includes = TRUE`), and in front of
#' Markdown link and image targets, reference link definitions and HTML `src`/`href` values (when `paths = TRUE`).
#' Absolute paths, paths from the project root (starting with `/`), URLs and anchors are left alone. Link and
#' image targets are only changed if the file exists relative to `source_dir`, so nothing that isn't a local file
#' is touched. Lines in code chunks are skipped.
#'
#' @param lines Character vector of lines.
#' @param prefix Relative path from the new file's folder to the source file's folder, such as `"../.."`.
#' @param source_dir The folder of the original file.
#' @keywords internal
#' @noRd
.rewrite_relative_paths <- function(lines, prefix, source_dir = ".", includes = TRUE, paths = TRUE) {
	if (identical(prefix, ".") || !nzchar(prefix) || !length(lines)) {
		return(lines)
	}
	# TRUE for ordinary Markdown lines, the ones .code_or_yaml_lines() doesn't flag. Paths in code are left alone: an
	# R chunk reading "data/x.csv" runs from wherever Quarto runs it, not from the Markdown file's folder
	prose <- !.code_or_yaml_lines(lines)

	# `pattern` captures the path in its first group
	prefix_paths <- function(x, pattern, check_file) {
		.replace_matches(x, pattern, function(link) {
			# The path is replaced where the pattern captured it, not wherever its text first appears: in
			# `[logo.png]: logo.png` that would be the label
			m <- regexpr(pattern, link, perl = TRUE)
			from <- attr(m, "capture.start")[1]
			to <- from + attr(m, "capture.length")[1] - 1L
			path <- substr(link, from, to)
			# Only paths to files that exist beside the source are changed. Anything else might be a web address or a
			# page the site serves, and adding a prefix would break it
			if (!.is_relative_path(path) || (check_file && !.local_file_exists(path, source_dir))) {
				return(link)
			}
			paste0(substr(link, 1L, from - 1L), prefix, "/", sub("^\\./", "", path), substr(link, to + 1L, nchar(link)))
		})
	}

	x <- lines[prose]
	if (includes) {
		# An include is resolved when Quarto renders, so the file needn't exist yet
		x <- prefix_paths(x, "\\{\\{<\\s*include\\s+([^ >]+)\\s*>\\}\\}", check_file = FALSE)
	}
	if (paths) {
		# Link and image targets: ](path), ](<path>) and ](path "title")
		x <- prefix_paths(x, "\\]\\(<?([^)\\s>]+)>?(?:\\s+\"[^\"]*\")?\\)", check_file = TRUE)
		# Reference definitions: [id]: path (not footnotes)
		x <- prefix_paths(x, "^ {0,3}\\[(?!\\^)[^]]+\\]:\\s+<?([^\\s>]+)>?", check_file = TRUE)
		# HTML attributes
		x <- prefix_paths(x, "\\b(?:src|href)=\"([^\"]+)\"", check_file = TRUE)
	}
	lines[prose] <- x
	lines
}

#' Is a link target a relative path? (internal)
#' @keywords internal
#' @noRd
.is_relative_path <- function(path) {
	nzchar(path) && !grepl("^(#|/|\\\\|[A-Za-z]:|[A-Za-z][A-Za-z0-9+.-]*:)", path)
}

#' Does a link target point to a file beside the source? (internal)
#'
#' Ignores any `#fragment` or `?query`, and decodes `%20` and the like.
#' @keywords internal
#' @noRd
.local_file_exists <- function(path, source_dir) {
	path <- sub("[#?].*$", "", path)
	if (!nzchar(path)) {
		return(FALSE)
	}
	file.exists(file.path(source_dir, utils::URLdecode(path)))
}

#' Relative path from one folder to another (internal)
#'
#' @param from,to Folder paths. They need not exist.
#' @return A path such as `"../.."` or `"../src"`, or `"."` if they are the same folder.
#' @keywords internal
#' @noRd
.relative_path <- function(from, to) {
	parts <- function(x) {
		x <- normalizePath(x, winslash = "/", mustWork = FALSE)
		strsplit(x, "/", fixed = TRUE)[[1]]
	}
	from_parts <- parts(from)
	to_parts <- parts(to)

	same <- if (.Platform$OS.type == "windows") function(a, b) tolower(a) == tolower(b) else `==`
	n <- min(length(from_parts), length(to_parts))
	common <- 0L
	while (common < n && same(from_parts[common + 1L], to_parts[common + 1L])) {
		common <- common + 1L
	}

	up <- rep("..", length(from_parts) - common)
	down <- to_parts[seq_len(length(to_parts) - common) + common]
	rel <- c(up, down)
	if (!length(rel)) "." else paste(rel, collapse = "/")
}

#' A path to `file` relative to `dir` (internal)
#' @keywords internal
#' @noRd
.path_from <- function(dir, file) {
	rel <- .relative_path(dir, dirname(file))
	if (identical(rel, ".")) basename(file) else paste0(rel, "/", basename(file))
}

# Helpers: links between pages ----

#' Pandoc's identifier for a heading's plain text, before making it unique (internal)
#'
#' Follows Pandoc's `auto_identifiers` rules: lower case; keep letters, digits, `_`, `-` and `.`; words joined by
#' `-`; anything before the first letter dropped; `"section"` if nothing is left.
#' @keywords internal
#' @noRd
.pandoc_ident <- function(plain) {
	x <- stringi::stri_trans_tolower(plain)
	x <- stringi::stri_replace_all_regex(x, "[^\\p{L}\\p{N}_.\\-\\s]", "")
	x <- stringi::stri_replace_all_regex(stringi::stri_trim_both(x), "\\s+", "-")
	x <- stringi::stri_replace_first_regex(x, "^[^\\p{L}]+", "")
	ifelse(nzchar(x), x, "section")
}

#' Make an identifier unique among those used so far, as Pandoc does (internal)
#' @keywords internal
#' @noRd
.unique_ident <- function(base, used) {
	if (!base %in% used) {
		return(base)
	}
	k <- 1L
	while (paste0(base, "-", k) %in% used) {
		k <- k + 1L
	}
	paste0(base, "-", k)
}

#' Every anchor a Markdown document defines, with its line (internal)
#'
#' Headings give their explicit `{#id}` or, failing that, Pandoc's automatic identifier. Other explicit ids come
#' from attribute blocks on spans, divs, images and tables, including the empty bookmark spans `[]{#id}` that
#' Pandoc's Word reader writes.
#'
#' @return A data frame with columns `id` and `line`, in document order.
#' @keywords internal
#' @noRd
.document_anchors <- function(lines) {
	code <- .code_or_yaml_lines(lines)
	heading <- .is_heading_line(lines)
	ids <- character()
	at <- integer()
	used <- character()

	for (i in which(!code)) {
		attr_ids <- .attribute_ids(lines[i])
		if (heading[i]) {
			trailing <- regmatches(lines[i], regexpr("\\{[^{}]*\\}[ \t]*$", lines[i]))
			explicit <- if (length(trailing)) .attribute_ids(trailing) else character()
			id <- if (length(explicit)) {
				explicit[1]
			} else {
				.unique_ident(.pandoc_ident(.heading_plain(.heading_text(lines[i]))), used)
			}
			used <- c(used, id)
			attr_ids <- unique(c(id, attr_ids))
		}
		ids <- c(ids, attr_ids)
		at <- c(at, rep(i, length(attr_ids)))
	}
	data.frame(id = ids, line = at, stringsAsFactors = FALSE)
}

#' Ids in the attribute blocks on a line (internal)
#' @keywords internal
#' @noRd
.attribute_ids <- function(line) {
	blocks <- regmatches(line, gregexpr("\\{[^{}]*\\}", line))[[1]]
	if (!length(blocks)) {
		return(character())
	}
	found <- regmatches(blocks, gregexpr("(?<=[{\\s])#[^\\s}#]+", blocks, perl = TRUE))
	sub("^#", "", unlist(found))
}

#' Point links to anchors on other pages at those pages (internal)
#'
#' @param lines The page's lines.
#' @param page The page's number.
#' @param anchors Data frame from `.document_anchors()` with `page` and `top` columns added.
#' @param page_dirs Each page's folder.
#' @return A list with `lines` and `unresolved` (ids that no page defines).
#' @keywords internal
#' @noRd
.rewrite_anchor_links <- function(lines, page, anchors, page_dirs) {
	unresolved <- character()
	# TRUE for ordinary Markdown lines: links inside code chunks are code, not links
	prose <- !.code_or_yaml_lines(lines)
	# ](#id) and ](#id "title"), capturing the id and the title
	link_pattern <- "\\]\\(#([^)\\s]+)((?:\\s+\"[^\"]*\")?)\\)"
	lines[prose] <- .replace_matches(lines[prose], link_pattern, function(link) {
		id <- sub(link_pattern, "\\1", link, perl = TRUE)
		title <- sub(link_pattern, "\\2", link, perl = TRUE)
		hit <- which(anchors$id == id)[1]
		if (is.na(hit)) {
			unresolved <<- c(unresolved, id)
			return(link)
		}
		target <- anchors$page[hit]
		if (target == page) {
			return(link)
		}
		href <- .path_from(page_dirs[page], file.path(page_dirs[target], "index.qmd"))
		if (!anchors$top[hit]) {
			href <- paste0(href, "#", id)
		}
		paste0("](", href, title, ")")
	})
	list(lines = lines, unresolved = unresolved)
}

# Helpers: setup and re-runs ----

#' Check the `setup` argument (internal)
#' @keywords internal
#' @noRd
.check_setup <- function(setup, qmd) {
	if (!is.character(setup) || length(setup) != 1) {
		cli::cli_abort("{.arg setup} must be a single file path.", class = "knittogether_error")
	}
	if (qmd == "none") {
		cli::cli_abort(
			"{.arg setup} needs {.code qmd = \"separate\"} or {.code qmd = \"embed\"}, so there's a page to add it to.",
			class = "knittogether_error"
		)
	}
	if (!file.exists(setup)) {
		cli::cli_abort("Setup file not found: {.file {setup}}", class = "knittogether_error")
	}
	if (!tolower(tools::file_ext(setup)) %in% c("r", "qmd", "md")) {
		cli::cli_abort(
			"{.arg setup} must be an {.file .R}, {.file .qmd} or {.file .md} file.",
			class = "knittogether_error"
		)
	}
	invisible(setup)
}

#' Lines that bring the setup file into a page (internal)
#' @keywords internal
#' @noRd
.setup_lines <- function(setup, dir) {
	path <- .path_from(dir, setup)
	if (tolower(tools::file_ext(setup)) == "r") {
		c("```{r knittogether-setup}", "#| include: false", paste0("source(", deparse(path), ")"), "```")
	} else {
		paste0("{{< include ", path, " >}}")
	}
}

#' Record the page folders made, and remove generated files from ones no longer made (internal)
#' @keywords internal
#' @noRd
.update_split_manifest <- function(output_dir, slugs) {
	manifest <- file.path(output_dir, ".knittogether-split")
	old <- if (file.exists(manifest)) readLines(manifest, warn = FALSE) else character()
	for (slug in setdiff(old, slugs)) {
		dir <- file.path(output_dir, slug)
		if (!dir.exists(dir)) {
			next
		}
		unlink(file.path(dir, c("index.qmd", "output.md")))
		left <- list.files(dir, all.files = TRUE, no.. = TRUE)
		if (length(left)) {
			cli::cli_warn(c(
				"{.file {dir}} is no longer a page, so its generated files were removed.",
				"i" = "It still has other files, so the folder was kept: {.file {left}}."
			))
		} else {
			unlink(dir, recursive = TRUE)
			cli::cli_inform("Removed {.file {dir}}, which is no longer a page.")
		}
	}
	writeLines(slugs, manifest)
	invisible(manifest)
}

#' Quote a string for YAML (internal)
#'
#' Wraps the value in double quotes, escaping backslashes and double quotes, so titles containing `"` or `\`
#' don't break the front matter.
#' @keywords internal
#' @noRd
.yaml_string <- function(x) {
	x <- gsub("\\\\", "\\\\\\\\", x)
	x <- gsub("\"", "\\\\\"", x)
	paste0("\"", x, "\"")
}
