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
#'   points to a file that exists beside the source file, so paths from the project root (starting `/`) and web
#'   addresses are left alone.
#' * **Links between pages** (when `qmd` is `"separate"` or `"embed"`). A link to a heading or bookmark on another
#'   page, such as a Word cross-reference, is pointed at that page. Links whose target can't be found are left
#'   alone and listed in a message.
#'
#' When Quarto renders the site, each page runs in its own R session. So filled code chunks need their data loaded
#' on every page. Give `setup` a file that does this, and it's added to the top of each page.
#'
#' When `output_dir` is one folder, or `NULL` for the working directory, `split_markdown()` lists the page folders it
#' made in a file called `.knittogether-split` inside it. If a later run no longer makes one of them, because a
#' heading was renamed or removed, the files `split_markdown()` wrote there are deleted. Otherwise the old page would
#' stay in the site's navigation. Any other files in that folder are left alone, with a warning.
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
#'   * `"none"`: no landing page. Every section gets a folder, and anything before the first split point is saved to
#'     `split_preamble.md` beside the input file.
#'
#'   With `"first"`, other fields in the document's YAML front matter go into the landing page's
#'   YAML. For options every page needs, such as `bibliography`, use a `_metadata.yml` file in `output_dir`.
#' @param setup
#'   Optional path to a file that loads packages and data for every page: an `.R` script, which each page runs with
#'   `source()` in a hidden chunk, or a `.qmd` or `.md` file, which each page includes. Needs `qmd` to be
#'   `"separate"` or `"embed"`.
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
	landing = c("first", "none"),
	setup = NULL,
	overwrite = TRUE
) {
	qmd <- match.arg(qmd)
	landing <- match.arg(landing)
	has_landing <- landing == "first"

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

	# Step 2: one page per section. Each page remembers the lines of the document it covers (`from`, `to`) and the
	# line of its heading (`top_line`). Links to an anchor are later pointed at the page that holds the anchor's line,
	# and at the page itself, with no #fragment, when the anchor is the heading that became its title.
	ends <- c(split_at[-1] - 1L, length(lines))
	pages <- lapply(seq_along(split_at), function(i) {
		start <- split_at[i]
		list(
			title = .heading_text(lines[start]),
			# The heading becomes the page's YAML title, so it's dropped from the body to avoid showing it twice. With
			# qmd = "none" there's no YAML, so it stays.
			body = if (qmd == "none") lines[start:ends[i]] else lines[.seq2(start + 1L, ends[i])],
			from = start,
			to = ends[i],
			top_line = start,
			yaml = NULL
		)
	})

	# Content before the first split point, such as YAML front matter, belongs to no section, so it goes on the landing
	# page or into a file of its own
	preamble_lines <- lines[seq_len(split_at[1] - 1L)]
	preamble_path <- NULL
	if (has_landing) {
		pages[[1]] <- .landing_page(pages[[1]], preamble_lines, qmd)
	} else if (any(nzchar(trimws(preamble_lines)))) {
		# With no landing page to put it on, the preamble is kept beside the input, as it may hold the writer's text
		preamble_path <- file.path(source_dir, "split_preamble.md")
	}

	# Step 3: where each page goes. Folders are named after headings. The landing page goes in output_dir itself, so
	# it needs no folder name.
	section_titles <- vapply(if (has_landing) pages[-1] else pages, `[[`, "", "title")
	slugs <- .unique_slugs(.heading_plain(section_titles))
	if (length(output_dir) > 1) {
		# The user gave a folder for each page
		if (length(output_dir) != length(pages)) {
			cli::cli_abort(
				"{.arg output_dir} has {length(output_dir)} folders but the file has {length(pages)} pages.",
				class = "knittogether_error"
			)
		}
		page_dirs <- output_dir
	} else {
		section_dirs <- if (is.null(output_dir)) slugs else file.path(output_dir, slugs)
		page_dirs <- if (has_landing) c(output_dir %||% ".", section_dirs) else section_dirs
	}
	page_files <- file.path(page_dirs, if (qmd == "embed") "index.qmd" else "output.md")
	qmd_files <- if (qmd == "separate") file.path(page_dirs, "index.qmd") else character()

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
			.rewrite_relative_paths(bodies[[i]], prefix = .relative_path(page_dirs[i], source_dir), source_dir)
		})
		bodies <- .rewrite_page_links(bodies, lines, pages, page_dirs)
	}

	# Step 5: write the files
	if (!is.null(preamble_path)) {
		writeLines(preamble_lines, preamble_path)
		cli::cli_inform("Content before the first split point was saved to {.file {preamble_path}} rather than dropped.")
	}
	for (i in seq_along(pages)) {
		dir.create(page_dirs[i], recursive = TRUE, showWarnings = FALSE)
		if (qmd == "embed") {
			writeLines(c(.page_header(pages[[i]], i, setup, page_dirs[i]), bodies[[i]]), page_files[i])
			next
		}
		writeLines(bodies[[i]], page_files[i])
		if (qmd == "separate") {
			writeLines(c(.page_header(pages[[i]], i, setup, page_dirs[i]), "{{< include output.md >}}"), qmd_files[i])
		}
	}

	# A renamed or removed heading leaves its old folder behind, still listed in the site's navigation. The manifest
	# records the folders made, so the next run can remove ones it no longer makes. It's only kept for one output
	# folder holding all the pages (NULL is the working directory): with a folder per page given by the user, there's
	# no one place to look.
	if (length(output_dir) <= 1) {
		.update_split_manifest(output_dir %||% ".", slugs)
	}

	c(preamble_path, page_files)
}

# Helpers: pages ----

#' Put the text before the first heading on the landing page (internal)
#'
#' The first section becomes the landing page, so the preamble (YAML front matter and any text before the first
#' split point) goes at the top of it.
#'
#' @param page The first section's page.
#' @param preamble_lines The lines before the first split point.
#' @param qmd As in `split_markdown()`.
#' @return `page`, with the preamble added.
#' @keywords internal
#' @noRd
.landing_page <- function(page, preamble_lines, qmd) {
	# The line that closes the YAML front matter, or 0 when there is none
	front_end <- max(0L, .front_matter_end(preamble_lines), na.rm = TRUE)
	yaml <- preamble_lines[.seq2(2L, front_end - 1L)]
	# The document's YAML title is the report's title, so it wins over the section heading
	page$title <- .yaml_title(yaml) %||% page$title
	# split_markdown() writes its own title and order for every page, and YAML doesn't allow a key twice
	page$yaml <- yaml[!grepl("^(title|order):", yaml)]
	page$from <- 1L
	# With qmd = "none" there's no Quarto file to take the YAML, so the preamble is kept as it was
	page$body <- if (qmd == "none") {
		c(preamble_lines, page$body)
	} else {
		.join_blocks(.trim_blank(preamble_lines[seq_along(preamble_lines) > front_end]), .trim_blank(page$body))
	}
	page
}

#' The lines at the top of a page's Quarto file: its YAML, then the setup (internal)
#'
#' @param page One page from `split_markdown()`, with its `title` and any extra `yaml` lines.
#' @param order The page's position, which Quarto's automatic side navigation follows.
#' @param setup The `setup` file, or `NULL`.
#' @param page_dir The page's folder, which the path to `setup` is written from.
#' @keywords internal
#' @noRd
.page_header <- function(page, order, setup, page_dir) {
	# The title is quoted so a `"` or `\` in a heading can't break the YAML. `order` keeps the side navigation in
	# document order rather than alphabetical.
	title <- paste0("\"", gsub("([\"\\\\])", "\\\\\\1", page$title), "\"")
	yaml <- c("---", paste0("title: ", title), paste0("order: ", order), page$yaml, "---", "")
	if (is.null(setup)) {
		return(yaml)
	}
	# Quarto renders each page in its own R session, so every page needs the setup, not just the first
	setup_path <- .path_from(page_dir, setup)
	if (tolower(tools::file_ext(setup)) == "r") {
		c(yaml, "```{r knittogether-setup}", "#| include: false", paste0("source(", deparse(setup_path), ")"), "```", "")
	} else {
		c(yaml, paste0("{{< include ", setup_path, " >}}"), "")
	}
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
	# Accented letters become plain ones first, so "Résumé" gives "resume" rather than "r-sum"
	slugs <- gsub("[^a-z0-9]+", "-", tolower(stringi::stri_trans_general(x, "Latin-ASCII")))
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

# Helpers: footnotes ----

#' Move footnote definitions to the pages that refer to them (internal)
#'
#' Pandoc writes every footnote definition at the end of the document, which would leave them all on the last page.
#' Each definition is taken off its page and added to the end of every page that refers to `[^id]`. A definition
#' that no page refers to stays on its own page.
#'
#' @param bodies List of character vectors, one per page.
#' @return The list with definitions moved.
#' @keywords internal
#' @noRd
.move_footnotes <- function(bodies) {
	definition_pattern <- "^ {0,3}\\[\\^([^]\\s]+)\\]:"
	definitions <- list()
	defined_on <- integer()
	references <- vector("list", length(bodies))

	# Step 1: take the definitions off each page, and note which footnotes each page refers to. A definition is its
	# `[^id]: ...` line and the indented or blank lines after it, which Pandoc writes for a footnote with more than one
	# paragraph.
	for (page in seq_along(bodies)) {
		lines <- bodies[[page]]
		taken <- logical(length(lines))
		# A `[^1]:` line inside a code chunk is code that happens to look like a footnote
		for (start in which(!.code_or_yaml_lines(lines) & grepl(definition_pattern, lines, perl = TRUE))) {
			end <- start
			while (end < length(lines) && (!nzchar(trimws(lines[end + 1L])) || grepl("^(    |\t)", lines[end + 1L]))) {
				end <- end + 1L
			}
			id <- sub(paste0(definition_pattern, ".*"), "\\1", lines[start], perl = TRUE)
			# The first definition of an id wins, as in Pandoc. Its page is kept in case nothing refers to it.
			if (!taken[start] && is.null(definitions[[id]])) {
				definitions[[id]] <- .trim_blank(lines[start:end])
				defined_on[id] <- page
			}
			taken[start:end] <- TRUE
		}
		bodies[[page]] <- lines[!taken]
		prose <- bodies[[page]][!.code_or_yaml_lines(bodies[[page]])]
		found <- unlist(regmatches(prose, gregexpr("\\[\\^([^]\\s]+)\\]", prose, perl = TRUE)))
		references[[page]] <- unique(gsub("^\\[\\^|\\]$", "", found))
	}
	if (!length(definitions)) {
		return(bodies)
	}

	# Step 2: add each page's footnotes to its end
	referenced_anywhere <- unique(unlist(references))
	lapply(seq_along(bodies), function(page) {
		# A footnote no page refers to stays where it was rather than being lost
		unreferenced_here <- setdiff(names(defined_on)[defined_on == page], referenced_anywhere)
		ids <- c(intersect(references[[page]], names(definitions)), unreferenced_here)
		if (!length(ids)) {
			return(bodies[[page]])
		}
		.join_blocks(.trim_blank(bodies[[page]]), do.call(.join_blocks, unname(definitions[ids])))
	})
}

# Helpers: paths ----

#' Rewrite relative paths for a file moved to another folder (internal)
#'
#' Puts `prefix` in front of each relative path in `{{< include ... >}}`, Markdown link and image targets, reference
#' link definitions and HTML `src`/`href` values.
#' Absolute paths, paths from the project root (starting with `/`), URLs and anchors are left alone. Link and
#' image targets are only changed if the file exists relative to `source_dir`, so nothing that isn't a local file
#' is touched. Lines in code chunks are skipped.
#'
#' @param lines Character vector of lines.
#' @param prefix Relative path from the new file's folder to the source file's folder, such as `"../.."`.
#' @param source_dir The folder of the original file.
#' @keywords internal
#' @noRd
.rewrite_relative_paths <- function(lines, prefix, source_dir = ".") {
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
			# Absolute paths, paths from the project root, web addresses and #anchors work from any folder already
			relative <- nzchar(path) && !grepl("^(#|/|\\\\|[A-Za-z]:|[A-Za-z][A-Za-z0-9+.-]*:)", path)
			# A link or image must also point to a file beside the source. Anything else might be a page the site serves,
			# and adding a prefix would break it. The file name is read without any #fragment or ?query, and with %20 and
			# the like decoded.
			file <- utils::URLdecode(sub("[#?].*$", "", path))
			if (!relative || (check_file && !(nzchar(file) && file.exists(file.path(source_dir, file))))) {
				return(link)
			}
			paste0(substr(link, 1L, from - 1L), prefix, "/", sub("^\\./", "", path), substr(link, to + 1L, nchar(link)))
		})
	}

	x <- lines[prose]
	# An include is resolved when Quarto renders, so the file needn't exist yet
	x <- prefix_paths(x, "\\{\\{<\\s*include\\s+([^ >]+)\\s*>\\}\\}", check_file = FALSE)
	# Link and image targets: ](path), ](<path>) and ](path "title")
	x <- prefix_paths(x, "\\]\\(<?([^)\\s>]+)>?(?:\\s+\"[^\"]*\")?\\)", check_file = TRUE)
	# Reference definitions: [id]: path (not footnotes)
	x <- prefix_paths(x, "^ {0,3}\\[(?!\\^)[^]]+\\]:\\s+<?([^\\s>]+)>?", check_file = TRUE)
	# HTML src and href attributes
	x <- prefix_paths(x, "\\b(?:src|href)=\"([^\"]+)\"", check_file = TRUE)
	lines[prose] <- x
	lines
}

#' Relative path from one folder to another (internal)
#'
#' @param from,to Folder paths. They need not exist.
#' @return A path such as `"../.."` or `"../src"`, or `"."` if they are the same folder.
#' @keywords internal
#' @noRd
.relative_path <- function(from, to) {
	parts <- function(x) {
		# normalizePath() leaves a path that doesn't exist yet as it is on Linux and macOS, and doesn't expand short
		# Windows names (RUNNER~1) or symlinks (macOS's /var -> /private/var) in it. So make it absolute, then normalise
		# its longest part that does exist and add the rest back. Both folders then spell their shared part the same way.
		if (!grepl("^(/|\\\\|[A-Za-z]:|~)", x)) {
			x <- file.path(getwd(), x)
		}
		x <- gsub("\\\\", "/", path.expand(x))
		rest <- character()
		while (!file.exists(x) && dirname(x) != x) {
			rest <- c(basename(x), rest)
			x <- dirname(x)
		}
		x <- normalizePath(x, winslash = "/", mustWork = FALSE)
		strsplit(paste(c(sub("/$", "", x), rest), collapse = "/"), "/", fixed = TRUE)[[1]]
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

#' Point links to headings and bookmarks at the page they ended up on (internal)
#'
#' @param bodies Each page's lines.
#' @param lines The original document, where anchors are looked up.
#' @param pages The pages from `split_markdown()`, with the lines each one covers.
#' @param page_dirs Each page's folder.
#' @return `bodies`, with links rewritten.
#' @keywords internal
#' @noRd
.rewrite_page_links <- function(bodies, lines, pages, page_dirs) {
	anchors <- .document_anchors(lines)
	from <- vapply(pages, `[[`, integer(1), "from")
	to <- vapply(pages, `[[`, integer(1), "to")
	anchors$page <- vapply(anchors$line, function(l) which(from <= l & to >= l)[1], integer(1))
	# A link to the heading that became a page's title should open that page. The heading itself is now in the YAML,
	# so a #fragment pointing at it would lead nowhere
	tops <- vapply(pages, `[[`, integer(1), "top_line")
	anchors$top <- anchors$line %in% tops
	# Pandoc links to the first of two identical ids, so the later ones can't be reached
	anchors <- anchors[!is.na(anchors$page) & !duplicated(anchors$id), , drop = FALSE]

	# ](#id) and ](#id "title"), capturing the id and the title
	link_pattern <- "\\]\\(#([^)\\s]+)((?:\\s+\"[^\"]*\")?)\\)"
	unresolved <- character()
	bodies <- lapply(seq_along(bodies), function(page) {
		body <- bodies[[page]]
		# Links inside code chunks are code, not links
		prose <- !.code_or_yaml_lines(body)
		body[prose] <- .replace_matches(body[prose], link_pattern, function(link) {
			id <- sub(link_pattern, "\\1", link, perl = TRUE)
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
			paste0("](", href, sub(link_pattern, "\\2", link, perl = TRUE), ")")
		})
		body
	})

	unresolved <- unique(unresolved)
	if (length(unresolved)) {
		cli::cli_inform(c(
			"i" = "{length(unresolved)} link{?s} point{?s/} to an anchor that isn't in the document, so {?it was/they were} left as {?it is/they are}: {.val {paste0('#', unresolved)}}."
		))
	}
	bodies
}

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
			id <- explicit[1]
			if (is.na(id)) {
				# Pandoc makes a repeated heading's id unique by adding -1, -2 and so on
				base <- .pandoc_ident(.heading_plain(.heading_text(lines[i])))
				id <- base
				k <- 0L
				while (id %in% used) {
					k <- k + 1L
					id <- paste0(base, "-", k)
				}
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
