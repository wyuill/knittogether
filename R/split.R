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
#' Moving sections into folders also moves things that pointed between them. `split_markdown()` fixes them:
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
#' Each page is run in its own R session when Quarto renders the site, so filled code chunks need their data
#' loaded on every page. Give `setup` a file that does this and it's included at the top of each page.
#'
#' When `output_dir` is one folder, the page folders made are listed in a file called `.knittogether-split` inside
#' it. When a later run no longer makes one of them (because a heading was renamed or removed), the files
#' `split_markdown()` wrote there are deleted, so the old page doesn't stay in the navigation. Any other files in
#' that folder are left, with a warning.
#'
#' @param markdown_file
#'   Path to the Markdown file to split.
#' @param output_dir
#'   Where to write the pages. A single folder (the usual choice) puts the landing page in it and a folder for each
#'   other section inside it, named after its heading. `NULL` (the default) does the same in the working directory.
#'   Otherwise, give one folder per page, landing page first.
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
#'   Defaults to `TRUE`.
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

	if (!file.exists(markdown_file)) {
		cli::cli_abort("File not found: {.file {markdown_file}}", class = "knittogether_error")
	}
	if (!is.null(setup)) {
		.check_setup(setup, qmd)
	}

	lines <- readLines(markdown_file, warn = FALSE)
	code <- .code_or_yaml_lines(lines)

	# Split points outside code chunks and YAML
	split_idx <- which(grepl(split_pattern, lines) & !code)
	if (length(split_idx) == 0) {
		cli::cli_abort(
			"No lines in {.file {markdown_file}} match {.arg split_pattern} {.val {split_pattern}}.",
			class = "knittogether_error"
		)
	}

	# Content before the first split point (for example YAML front matter) is not part of any section
	preamble_lines <- if (split_idx[1] > 1) lines[seq_len(split_idx[1] - 1)] else character()
	front <- .split_front_matter(preamble_lines)
	doc_title <- .yaml_title(front$yaml)
	extra_yaml <- .yaml_without(front$yaml, c("title", "order"))

	ends <- c(split_idx[-1] - 1L, length(lines))
	n_sec <- length(split_idx)

	# Each page: its title, its body, the original lines it covers (for anchors), the line of the heading that
	# became its title, and any extra YAML
	section_page <- function(i) {
		heading <- lines[split_idx[i]]
		list(
			title = .heading_text(heading),
			slug_from = .heading_plain(.heading_text(heading)),
			body = if (qmd == "none") lines[split_idx[i]:ends[i]] else lines[.seq2(split_idx[i] + 1L, ends[i])],
			from = split_idx[i],
			to = ends[i],
			top_line = split_idx[i],
			yaml = NULL
		)
	}

	pages <- lapply(seq_len(n_sec), section_page)

	if (landing == "first") {
		first <- pages[[1]]
		first$title <- doc_title %||% first$title
		first$body <- if (qmd == "none") {
			c(preamble_lines, first$body)
		} else {
			.join_blocks(.trim_blank(front$body), .trim_blank(first$body))
		}
		first$from <- 1L
		first$yaml <- extra_yaml
		pages[[1]] <- first
	} else if (landing == "preamble") {
		if (!any(nzchar(trimws(front$body)))) {
			cli::cli_abort(
				c(
					"{.code landing = \"preamble\"} needs content before the first split point, and {.file {markdown_file}} has none.",
					"i" = "Use {.code landing = \"first\"} to make the first section the landing page."
				),
				class = "knittogether_error"
			)
		}
		pre_offset <- length(preamble_lines) - length(front$body)
		title <- doc_title
		top_line <- NA_integer_
		body <- front$body
		if (is.null(title)) {
			h <- which(.is_heading_line(body))[1]
			if (!is.na(h)) {
				title <- .heading_text(body[h])
				top_line <- pre_offset + h
				if (qmd != "none") body <- body[-h]
			} else {
				title <- tools::file_path_sans_ext(basename(markdown_file))
			}
		}
		pages <- c(
			list(list(
				title = title,
				slug_from = title,
				body = if (qmd == "none") preamble_lines else .trim_blank(body),
				from = 1L,
				to = split_idx[1] - 1L,
				top_line = top_line,
				yaml = extra_yaml
			)),
			pages
		)
	}

	has_landing <- landing != "none"
	n_pages <- length(pages)

	# Folders. Page folders come from the headings. Empty slugs get a name, and repeated headings get a numeric
	# suffix so that two sections with the same heading don't write to the same folder.
	sub_idx <- if (has_landing) .seq2(2L, n_pages) else seq_len(n_pages)
	slugs <- .unique_slugs(vapply(pages[sub_idx], `[[`, "", "slug_from"))

	if (is.null(output_dir) || length(output_dir) == 1) {
		root <- output_dir %||% "."
		page_dirs <- character(n_pages)
		if (has_landing) {
			page_dirs[1] <- root
		}
		page_dirs[sub_idx] <- if (is.null(output_dir)) slugs else file.path(output_dir, slugs)
	} else {
		if (length(output_dir) != n_pages) {
			cli::cli_abort(
				"{.arg output_dir} has {length(output_dir)} folders but the file has {n_pages} pages.",
				class = "knittogether_error"
			)
		}
		page_dirs <- output_dir
	}

	page_files <- file.path(page_dirs, if (qmd == "embed") "index.qmd" else "output.md")
	qmd_files <- if (qmd == "separate") file.path(page_dirs, "index.qmd") else character()

	source_dir <- dirname(markdown_file)

	preamble_path <- NULL
	if (!has_landing && any(nzchar(trimws(preamble_lines)))) {
		preamble_path <- file.path(source_dir, "split_preamble.md")
	}

	# Check every file before writing any, so a stop doesn't leave half a site
	for (path in c(preamble_path, page_files, qmd_files)) {
		check_overwrite(path, overwrite)
	}

	# Footnotes: move each definition to the pages that refer to it
	bodies <- .move_footnotes(lapply(pages, `[[`, "body"))

	if (qmd != "none") {
		if (isTRUE(rewrite_includes) || isTRUE(rewrite_paths)) {
			bodies <- lapply(seq_len(n_pages), function(i) {
				.rewrite_relative_paths(
					bodies[[i]],
					prefix = .relative_path(page_dirs[i], source_dir),
					source_dir = source_dir,
					includes = isTRUE(rewrite_includes),
					paths = isTRUE(rewrite_paths)
				)
			})
		}

		if (isTRUE(rewrite_links)) {
			anchors <- .document_anchors(lines)
			anchors$page <- .page_of_line(anchors$line, pages)
			anchors$top <- vapply(
				seq_len(nrow(anchors)),
				function(k) {
					p <- anchors$page[k]
					!is.na(p) && identical(anchors$line[k], pages[[p]]$top_line)
				},
				logical(1)
			)
			anchors <- anchors[!is.na(anchors$page) & !duplicated(anchors$id), , drop = FALSE]

			unresolved <- character()
			bodies <- lapply(seq_len(n_pages), function(i) {
				res <- .rewrite_anchor_links(bodies[[i]], i, anchors, page_dirs)
				unresolved <<- c(unresolved, res$unresolved)
				res$lines
			})
			unresolved <- unique(unresolved)
			if (length(unresolved)) {
				cli::cli_inform(c(
					"i" = "{length(unresolved)} link{?s} point{?s/} to an anchor that isn't in the document, so {?it was/they were} left as {?it is/they are}: {.val {paste0('#', unresolved)}}."
				))
			}
		}
	}

	if (!is.null(preamble_path)) {
		writeLines(preamble_lines, preamble_path)
		cli::cli_inform("Content before the first split point was saved to {.file {preamble_path}} rather than dropped.")
	}

	for (i in seq_len(n_pages)) {
		dir.create(page_dirs[i], recursive = TRUE, showWarnings = FALSE)
		yaml <- c(
			"---",
			paste0("title: ", .yaml_string(pages[[i]]$title)),
			paste0("order: ", i),
			pages[[i]]$yaml,
			"---",
			""
		)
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

	if (!is.null(output_dir) && length(output_dir) == 1) {
		.update_split_manifest(output_dir, slugs)
	}

	c(preamble_path, page_files)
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
	if (length(lines) && grepl("^---\\s*$", lines[1])) {
		end <- which(grepl("^(---|\\.\\.\\.)\\s*$", lines))
		end <- end[end > 1L][1]
		if (!is.na(end)) {
			return(list(yaml = lines[.seq2(2L, end - 1L)], body = lines[.seq2(end + 1L, length(lines))]))
		}
	}
	list(yaml = NULL, body = lines)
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
	# Position of each slug among those with the same name (1 for the first, 2 for the second, ...)
	repeat_n <- vapply(seq_along(slugs), function(i) sum(slugs[seq_len(i)] == slugs[i]), integer(1))
	ifelse(repeat_n > 1, paste0(slugs, "-", repeat_n), slugs)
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
	def_re <- "^ {0,3}\\[\\^([^]\\s]+)\\]:"
	defs <- list()
	def_origin <- character()
	cleaned <- vector("list", length(bodies))
	refs <- vector("list", length(bodies))

	for (p in seq_along(bodies)) {
		x <- bodies[[p]]
		code <- .code_or_yaml_lines(x)
		in_def <- logical(length(x))
		i <- 1L
		while (i <= length(x)) {
			if (!code[i] && grepl(def_re, x[i], perl = TRUE)) {
				id <- sub(paste0(def_re, ".*"), "\\1", x[i], perl = TRUE)
				j <- i + 1L
				while (j <= length(x) && (!nzchar(trimws(x[j])) || grepl("^(    |\t)", x[j]))) {
					j <- j + 1L
				}
				block <- .trim_blank(x[i:(j - 1L)])
				if (is.null(defs[[id]])) {
					defs[[id]] <- block
					def_origin[id] <- p
				}
				in_def[i:(j - 1L)] <- TRUE
				i <- j
			} else {
				i <- i + 1L
			}
		}
		keep <- x[!in_def]
		cleaned[[p]] <- keep
		scan <- keep[!.code_or_yaml_lines(keep)]
		found <- regmatches(scan, gregexpr("\\[\\^([^]\\s]+)\\]", scan, perl = TRUE))
		refs[[p]] <- unique(gsub("^\\[\\^|\\]$", "", unlist(found)))
	}

	if (!length(defs)) {
		return(bodies)
	}

	for (p in seq_along(cleaned)) {
		ids <- c(refs[[p]][refs[[p]] %in% names(defs)])
		orphans <- names(def_origin)[def_origin == p]
		orphans <- orphans[!vapply(orphans, function(id) any(vapply(refs, function(r) id %in% r, logical(1))), logical(1))]
		ids <- c(ids, orphans)
		if (!length(ids)) {
			next
		}
		notes <- do.call(.join_blocks, unname(defs[ids]))
		body <- .trim_blank(cleaned[[p]])
		cleaned[[p]] <- .join_blocks(body, notes)
	}
	cleaned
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
#' @param prefix Relative path from the new file's folder to the source file's folder, e.g. `"../.."`.
#' @param source_dir The folder of the original file.
#' @keywords internal
#' @noRd
.rewrite_relative_paths <- function(lines, prefix, source_dir = ".", includes = TRUE, paths = TRUE) {
	if (identical(prefix, ".") || !nzchar(prefix) || !length(lines)) {
		return(lines)
	}
	todo <- !.code_or_yaml_lines(lines)

	prefixed <- function(path) paste0(prefix, "/", sub("^\\./", "", path))

	sub_all <- function(x, re, group, check_file) {
		m <- gregexpr(re, x, perl = TRUE)
		regmatches(x, m) <- lapply(regmatches(x, m), function(found) {
			vapply(
				found,
				function(s) {
					path <- sub(re, paste0("\\", group), s, perl = TRUE)
					if (!.is_relative_path(path) || (check_file && !.local_file_exists(path, source_dir))) {
						return(s)
					}
					sub(path, prefixed(path), s, fixed = TRUE)
				},
				character(1),
				USE.NAMES = FALSE
			)
		})
		x
	}

	x <- lines[todo]
	if (includes) {
		x <- sub_all(x, "\\{\\{<\\s*include\\s+([^ >]+)\\s*>\\}\\}", 1, check_file = FALSE)
	}
	if (paths) {
		# Link and image targets: ](path), ](<path>) and ](path "title")
		x <- sub_all(x, "\\]\\(<?([^)\\s>]+)>?(?:\\s+\"[^\"]*\")?\\)", 1, check_file = TRUE)
		# Reference definitions: [id]: path (not footnotes)
		x <- sub_all(x, "^ {0,3}\\[(?!\\^)[^]]+\\]:\\s+<?([^\\s>]+)>?", 1, check_file = TRUE)
		# HTML attributes
		x <- sub_all(x, "\\b(?:src|href)=\"([^\"]+)\"", 1, check_file = TRUE)
	}
	lines[todo] <- x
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
	heading <- grepl("^#{1,6}([ \t]|$)", lines) & !code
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
	todo <- !.code_or_yaml_lines(lines)
	re <- "\\]\\(#([^)\\s]+)((?:\\s+\"[^\"]*\")?)\\)"
	x <- lines[todo]
	m <- gregexpr(re, x, perl = TRUE)
	regmatches(x, m) <- lapply(regmatches(x, m), function(found) {
		vapply(
			found,
			function(s) {
				id <- sub(re, "\\1", s, perl = TRUE)
				title <- sub(re, "\\2", s, perl = TRUE)
				hit <- which(anchors$id == id)
				if (!length(hit)) {
					unresolved <<- c(unresolved, id)
					return(s)
				}
				target <- anchors$page[hit[1]]
				if (target == page) {
					return(s)
				}
				href <- .path_from(page_dirs[page], file.path(page_dirs[target], "index.qmd"))
				if (!anchors$top[hit[1]]) {
					href <- paste0(href, "#", id)
				}
				paste0("](", href, title, ")")
			},
			character(1),
			USE.NAMES = FALSE
		)
	})
	lines[todo] <- x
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
