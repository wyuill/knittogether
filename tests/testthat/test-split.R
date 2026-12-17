test_that("markdown is split into folders with correct content (qmd = none)", {
	tmp_dir <- withr::local_tempdir()
	withr::local_dir(tmp_dir)
	tmp_md <- withr::local_tempfile(fileext = ".md")

	writeLines(c("# Heading 1", "", "Text1", "", "## subheading 1", "", "Text2", "", "# Heading 2", "", "Text3"), tmp_md)

	out <- split_markdown(tmp_md, qmd = "none", landing = "none")

	expect_length(out, 2)

	expect_true(dir.exists("heading-1"))
	expect_true(dir.exists("heading-2"))

	md1 <- readLines("heading-1/output.md")
	md2 <- readLines("heading-2/output.md")

	expect_equal(md1, c("# Heading 1", "", "Text1", "", "## subheading 1", "", "Text2", ""))

	expect_equal(md2, c("# Heading 2", "", "Text3"))
})

test_that("qmd files are created with correct yaml and include", {
	tmp_dir <- withr::local_tempdir()
	withr::local_dir(tmp_dir)
	tmp_md <- withr::local_tempfile(fileext = ".md")

	writeLines(c("# Heading 1", "Text1", "", "# Heading 2", "Text2"), tmp_md)

	split_markdown(tmp_md, qmd = "separate", landing = "none")

	expect_true(file.exists("heading-1/index.qmd"))
	expect_true(file.exists("heading-1/output.md"))

	qmd1 <- readLines("heading-1/index.qmd")

	expect_equal(qmd1, c("---", "title: \"Heading 1\"", "order: 1", "---", "", "{{< include output.md >}}"))

	md1 <- readLines("heading-1/output.md")
	expect_false(any(grepl("^# ", md1)))
})

test_that("include paths are rewritten when qmd != none and rewrite_includes = TRUE", {
	tmp_dir <- withr::local_tempdir()
	withr::local_dir(tmp_dir)
	tmp_md <- "report.md"

	writeLines(c("# Heading 1", "{{< include includes/example.qmd >}}"), tmp_md)

	split_markdown(tmp_md, qmd = "separate", landing = "none")

	md <- readLines("heading-1/output.md")

	expect_true(any(grepl("\\{\\{< include ../includes/example.qmd >\\}\\}", md)))
})

test_that("include paths are not rewritten when rewrite_includes = FALSE", {
	tmp_dir <- withr::local_tempdir()
	withr::local_dir(tmp_dir)
	tmp_md <- withr::local_tempfile(fileext = ".md")

	writeLines(c("# Heading 1", "{{< include includes/example.qmd >}}"), tmp_md)

	split_markdown(tmp_md, qmd = "separate", landing = "none", rewrite_includes = FALSE)

	md <- readLines("heading-1/output.md")

	expect_true(any(grepl("\\{\\{< include includes/example.qmd >\\}\\}", md)))
})

test_that("markdown is embedded directly in index.qmd when qmd = embed", {
	tmp_dir <- withr::local_tempdir()
	withr::local_dir(tmp_dir)
	tmp_md <- withr::local_tempfile(fileext = ".md")

	writeLines(c("# Heading 1", "Text1"), tmp_md)

	out <- split_markdown(tmp_md, qmd = "embed", landing = "none")

	expect_true(file.exists("heading-1/index.qmd"))
	expect_false(file.exists("heading-1/output.md"))

	qmd <- readLines("heading-1/index.qmd")

	expect_true(any(grepl("Text1", qmd)))
	expect_false(any(grepl("^# Heading", qmd)))
})

test_that("error is thrown when no split headers are found", {
	tmp_dir <- withr::local_tempdir()
	withr::local_dir(tmp_dir)
	tmp_md <- withr::local_tempfile(fileext = ".md")

	writeLines(c("No headings here", "Just text"), tmp_md)

	expect_error(split_markdown(tmp_md, qmd = "none"), "No lines.*match", class = "knittogether_error")
})


# Edge cases ----
test_that("a single output_dir gives each section its own subfolder", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(c("# Alpha", "", "a text", "# Beta", "", "b text"), md)
	paths <- split_markdown(md, output_dir = file.path(tmp, "out"), qmd = "none", landing = "none")
	expect_identical(readLines(file.path(tmp, "out", "alpha", "output.md")), c("# Alpha", "", "a text"))
	expect_identical(readLines(file.path(tmp, "out", "beta", "output.md")), c("# Beta", "", "b text"))
	expect_length(paths, 2L)
})

test_that("repeated headings get distinct folders", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(c("# Intro", "one", "# Intro", "two", "# Intro", "three"), md)
	withr::local_dir(tmp)
	split_markdown(md, qmd = "none", landing = "none")
	expect_true(all(c("intro", "intro-2", "intro-3") %in% list.dirs(tmp, full.names = FALSE, recursive = FALSE)))
	expect_identical(readLines(file.path(tmp, "intro-2", "output.md"))[2], "two")
})

test_that("a numbered folder name doesn't clash with a heading that already has it", {
	expect_identical(.unique_slugs(c("Methods", "Methods", "Methods 2")), c("methods", "methods-2", "methods-2-2"))
	expect_identical(.unique_slugs(c("Methods 2", "Methods", "Methods")), c("methods-2", "methods", "methods-3"))
})

test_that("with landing = \"none\", content before the first split point is kept in a file, not dropped", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(c("---", "title: Report", "---", "# First", "text"), md)
	paths <- suppressMessages(split_markdown(md, output_dir = file.path(tmp, "out"), qmd = "none", landing = "none"))
	preamble <- file.path(tmp, "split_preamble.md")
	expect_identical(normalizePath(paths[1], winslash = "/"), normalizePath(preamble, winslash = "/"))
	expect_identical(readLines(preamble), c("---", "title: Report", "---"))
})

test_that("titles containing quotes are escaped in the YAML header", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(c('# Say "hi"', "text"), md)
	split_markdown(md, output_dir = file.path(tmp, "out"), qmd = "separate", landing = "none")
	lines <- readLines(file.path(tmp, "out", "say-hi", "index.qmd"))
	expect_identical(lines[2], paste0("title: ", .yaml_string('Say "hi"')))
})

test_that(".yaml_string() escapes quotes and backslashes", {
	expect_identical(.yaml_string("plain"), "\"plain\"")
	expect_identical(.yaml_string('a"b'), '"a\\"b"')
	expect_identical(.yaml_string("a\\b"), "\"a\\\\b\"")
})

test_that("a '# comment' inside a code chunk is not a split point", {
	tmp <- withr::local_tempdir()
	withr::local_dir(tmp)
	writeLines(
		c("# Real section", "", "```{r}", "# a comment, not a heading", "x <- 1", "```", "", "# Second section", "Text"),
		"doc.md"
	)
	paths <- split_markdown("doc.md", qmd = "none", landing = "none")
	expect_length(paths, 2)
	expect_true(any(grepl("# a comment", readLines(paths[1]), fixed = TRUE)))
})

test_that("include paths account for a single parent output_dir", {
	tmp <- withr::local_tempdir()
	withr::local_dir(tmp)
	writeLines(c("# Heading 1", "{{< include includes/example.qmd >}}", "{{< include /from/root.qmd >}}"), "doc.md")
	split_markdown("doc.md", output_dir = "pages", qmd = "separate", landing = "none")
	md <- readLines(file.path("pages", "heading-1", "output.md"))
	expect_true(any(md == "{{< include ../../includes/example.qmd >}}"))
	expect_true(any(md == "{{< include /from/root.qmd >}}"))
})

test_that(".relative_path() walks up and down between folders", {
	tmp <- withr::local_tempdir()
	dir.create(file.path(tmp, "a", "b"), recursive = TRUE)
	dir.create(file.path(tmp, "c"))
	expect_equal(.relative_path(file.path(tmp, "a", "b"), tmp), "../..")
	expect_equal(.relative_path(file.path(tmp, "a", "b"), file.path(tmp, "c")), "../../c")
	expect_equal(.relative_path(tmp, tmp), ".")
})

# Landing page ----
test_that("landing = 'first' puts the first section at the root and the rest in folders", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(c("# Summary", "", "Key points.", "", "# Introduction", "", "Intro.", "", "# Findings", "", "Data."), md)
	out <- file.path(tmp, "report")
	paths <- split_markdown(md, output_dir = out, qmd = "separate")

	expect_identical(basename(dirname(paths)), c("report", "introduction", "findings"))
	expect_identical(
		readLines(file.path(out, "index.qmd")),
		c("---", "title: \"Summary\"", "order: 1", "---", "", "{{< include output.md >}}")
	)
	expect_identical(readLines(file.path(out, "output.md")), "Key points.")
	expect_identical(readLines(file.path(out, "findings", "index.qmd"))[3], "order: 3")
	expect_false(dir.exists(file.path(out, "summary")))
})

test_that("landing = 'first' uses the YAML title, keeps other YAML and puts preamble text first", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(
		c(
			"---",
			"title: 'Violence: a report'",
			"subtitle: Draft",
			"---",
			"",
			"Read this first.",
			"",
			"# Summary",
			"",
			"Key points.",
			"# Next",
			"x"
		),
		md
	)
	split_markdown(md, output_dir = file.path(tmp, "out"), qmd = "embed")
	page <- readLines(file.path(tmp, "out", "index.qmd"))
	expect_identical(page[1:5], c("---", "title: \"Violence: a report\"", "order: 1", "subtitle: Draft", "---"))
	body <- page[-(1:6)]
	expect_identical(body, c("Read this first.", "", "Key points."))
	expect_false(file.exists(file.path(tmp, "split_preamble.md")))
})

test_that("landing = 'preamble' makes the text before the first heading the landing page", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(c("# Report title", "", "Overview.", "", "## Summary", "s", "## Introduction", "i"), md)
	paths <- split_markdown(
		md,
		output_dir = file.path(tmp, "out"),
		split_pattern = "^## ",
		qmd = "embed",
		landing = "preamble"
	)
	expect_length(paths, 3)
	page <- readLines(file.path(tmp, "out", "index.qmd"))
	expect_identical(page[2], "title: \"Report title\"")
	expect_identical(page[-(1:5)], "Overview.")
	expect_true(file.exists(file.path(tmp, "out", "summary", "index.qmd")))
})

test_that("landing = 'preamble' errors when there is no preamble", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(c("# A", "a", "# B", "b"), md)
	expect_error(
		split_markdown(md, output_dir = file.path(tmp, "out"), landing = "preamble"),
		"needs content before",
		class = "knittogether_error"
	)
})

test_that("with qmd = 'none' the landing page is the root output.md, heading kept", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(c("# Summary", "s", "# Intro", "i"), md)
	paths <- split_markdown(md, output_dir = file.path(tmp, "out"))
	expect_identical(readLines(file.path(tmp, "out", "output.md")), c("# Summary", "s"))
	expect_identical(readLines(file.path(tmp, "out", "intro", "output.md")), c("# Intro", "i"))
})

test_that("a vector output_dir must have one folder per page, landing page included", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(c("# A", "a", "# B", "b"), md)
	expect_error(
		split_markdown(md, output_dir = file.path(tmp, c("x", "y", "z"))),
		"has 3 folders but the file has 2 pages",
		class = "knittogether_error"
	)
	paths <- split_markdown(md, output_dir = file.path(tmp, c("x", "y")))
	expect_identical(basename(dirname(paths)), c("x", "y"))
})

test_that("heading attributes and bookmark spans don't end up in titles or folder names", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(c("# Summary", "s", "# []{#_Toc1 .anchor}Local picture {#local}", "x"), md)
	split_markdown(md, output_dir = file.path(tmp, "out"), qmd = "separate")
	expect_identical(readLines(file.path(tmp, "out", "local-picture", "index.qmd"))[2], "title: \"Local picture\"")
})

# Footnotes ----
test_that("footnote definitions move to the page that refers to them", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(
		c(
			"# Summary",
			"",
			"First.[^1]",
			"",
			"# Local",
			"",
			"Second.[^2] Long.[^3]",
			"",
			"[^1]: Note one.",
			"",
			"[^2]: Note two.",
			"",
			"[^3]: Note three.",
			"",
			"    Second paragraph.",
			"",
			"[^9]: Nobody refers to me."
		),
		md
	)
	split_markdown(md, output_dir = file.path(tmp, "out"), qmd = "separate")
	p1 <- readLines(file.path(tmp, "out", "output.md"))
	p2 <- readLines(file.path(tmp, "out", "local", "output.md"))

	expect_identical(p1, c("First.[^1]", "", "[^1]: Note one."))
	expect_true("[^2]: Note two." %in% p2)
	expect_identical(p2[which(p2 == "[^3]: Note three.") + 2], "    Second paragraph.")
	expect_false(any(grepl("^\\[\\^[12]\\]:", p2[p2 != "[^2]: Note two."])))
	# An unreferenced note stays on the page it was on
	expect_true("[^9]: Nobody refers to me." %in% p2)
	expect_false(any(grepl("[^9]", p1, fixed = TRUE)))
})

test_that("a footnote referred to on two pages is copied to both", {
	bodies <- .move_footnotes(list(c("A.[^n]"), c("B.[^n]", "", "[^n]: Shared.")))
	expect_identical(bodies[[1]], c("A.[^n]", "", "[^n]: Shared."))
	expect_identical(bodies[[2]], c("B.[^n]", "", "[^n]: Shared."))
})

test_that("footnote syntax inside a code chunk is ignored", {
	bodies <- .move_footnotes(list(c("```", "[^1]: not a note", "x[^1]", "```"), c("Text.")))
	expect_identical(bodies, list(c("```", "[^1]: not a note", "x[^1]", "```"), c("Text.")))
})

# Paths ----
test_that("image and file paths are rewritten only for files that exist", {
	tmp <- withr::local_tempdir()
	dir.create(file.path(tmp, "media"))
	file.create(file.path(tmp, "media", "rId1.png"), file.path(tmp, "data.csv"))
	md <- file.path(tmp, "doc.md")
	writeLines(
		c(
			"# Summary",
			"s",
			"# Local",
			"![A plot](./media/rId1.png){width=\"1in\"}",
			"[Data](data.csv \"The data\") and [gone](missing.png)",
			"[web](https://example.com/media/rId1.png) [top](#summary) [abs](/media/rId1.png)",
			"[ref]: media/rId1.png",
			"<img src=\"media/rId1.png\">",
			"```",
			"![in code](media/rId1.png)",
			"```"
		),
		md
	)
	split_markdown(md, output_dir = file.path(tmp, "out"), qmd = "separate", rewrite_links = FALSE)
	p <- readLines(file.path(tmp, "out", "local", "output.md"))

	expect_identical(p[1], "![A plot](../../media/rId1.png){width=\"1in\"}")
	expect_identical(p[2], "[Data](../../data.csv \"The data\") and [gone](missing.png)")
	expect_identical(p[3], "[web](https://example.com/media/rId1.png) [top](#summary) [abs](/media/rId1.png)")
	expect_identical(p[4], "[ref]: ../../media/rId1.png")
	expect_identical(p[5], "<img src=\"../../media/rId1.png\">")
	expect_identical(p[7], "![in code](media/rId1.png)")
})

test_that("a reference whose label is its path has the path rewritten, not the label", {
	tmp <- withr::local_tempdir()
	file.create(file.path(tmp, "logo.png"))
	expect_identical(
		.rewrite_relative_paths(c("[logo.png]: logo.png", "![logo.png](logo.png)"), "..", tmp),
		c("[logo.png]: ../logo.png", "![logo.png](../logo.png)")
	)
})

test_that("rewrite_paths = FALSE leaves image paths alone", {
	tmp <- withr::local_tempdir()
	dir.create(file.path(tmp, "media"))
	file.create(file.path(tmp, "media", "a.png"))
	md <- file.path(tmp, "doc.md")
	writeLines(c("# S", "s", "# L", "![](media/a.png)"), md)
	split_markdown(md, output_dir = file.path(tmp, "out"), qmd = "separate", rewrite_paths = FALSE)
	expect_identical(readLines(file.path(tmp, "out", "l", "output.md")), "![](media/a.png)")
})

# Links between pages ----
test_that("links to anchors on other pages point to those pages", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(
		c(
			"# Summary",
			"",
			"See [the picture](#local-picture), [Table 3](#tbl3), [details](#sub-heading-details-more) and [here](#intro).",
			"",
			"[]{#intro .anchor}Intro.",
			"",
			"# Local picture",
			"",
			"[]{#tbl3 .anchor}Table 3",
			"",
			"## Sub heading: details & more",
			"",
			"Back to [the summary](#summary) or [missing](#nope)."
		),
		md
	)
	expect_message(split_markdown(md, output_dir = file.path(tmp, "out"), qmd = "separate"), "#nope")
	p1 <- readLines(file.path(tmp, "out", "output.md"))
	p2 <- readLines(file.path(tmp, "out", "local-picture", "output.md"))

	expect_match(p1[1], "[the picture](local-picture/index.qmd)", fixed = TRUE)
	expect_match(p1[1], "[Table 3](local-picture/index.qmd#tbl3)", fixed = TRUE)
	expect_match(p1[1], "[details](local-picture/index.qmd#sub-heading-details-more)", fixed = TRUE)
	expect_match(p1[1], "[here](#intro)", fixed = TRUE)
	expect_match(p2[6], "[the summary](../index.qmd)", fixed = TRUE)
	expect_match(p2[6], "[missing](#nope)", fixed = TRUE)
})

test_that("rewrite_links = FALSE and qmd = 'none' leave links alone", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(c("# A", "[b](#b)", "# B", "b"), md)
	split_markdown(md, output_dir = file.path(tmp, "x"), qmd = "separate", rewrite_links = FALSE)
	expect_identical(readLines(file.path(tmp, "x", "output.md")), "[b](#b)")
	split_markdown(md, output_dir = file.path(tmp, "y"))
	expect_identical(readLines(file.path(tmp, "y", "output.md")), c("# A", "[b](#b)"))
})

test_that(".pandoc_ident() follows Pandoc's auto_identifiers rules", {
	cases <- c(
		"Sub heading: details & more" = "sub-heading-details-more",
		"2. Results (2024)" = "results-2024",
		"Caf\u00e9 Na\u00efve" = "caf\u00e9-na\u00efve",
		"123" = "section",
		"!!!" = "section",
		"Already-hyphen_under.dot" = "already-hyphen_under.dot",
		"_under first" = "under-first",
		"A  double  space" = "a-double-space",
		"A - B" = "a---b"
	)
	expect_identical(.pandoc_ident(names(cases)), unname(cases))
	expect_identical(.pandoc_ident(.heading_plain("*Emph* and [link](http://x)")), "emph-and-link")
})

test_that("repeated headings get -1, -2 identifiers, and explicit ids are used as given", {
	a <- .document_anchors(c(
		"# Summary",
		"# Summary",
		"# Summary-1",
		"# 123",
		"# !!!",
		"# Other {#custom .x}",
		"```",
		"# not a heading",
		"```"
	))
	expect_identical(a$id, c("summary", "summary-1", "summary-1-1", "section", "section-1", "custom"))
	expect_identical(a$line, c(1L, 2L, 3L, 4L, 5L, 6L))
})

# Setup ----
test_that("an .R setup file is sourced at the top of every page", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(c("# A", "a", "# B", "b"), md)
	setup <- file.path(tmp, "R", "setup.R")
	dir.create(dirname(setup))
	writeLines("x <- 1", setup)
	split_markdown(md, output_dir = file.path(tmp, "site", "report"), qmd = "separate", setup = setup)

	root <- readLines(file.path(tmp, "site", "report", "index.qmd"))
	sub <- readLines(file.path(tmp, "site", "report", "b", "index.qmd"))
	expect_identical(root[6:9], c("```{r knittogether-setup}", "#| include: false", "source(\"../../R/setup.R\")", "```"))
	expect_identical(sub[8], "source(\"../../../R/setup.R\")")
	expect_identical(sub[length(sub)], "{{< include output.md >}}")
})

test_that("a .qmd setup file is included at the top of every page", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(c("# A", "a", "# B", "b"), md)
	setup <- file.path(tmp, "_setup.qmd")
	writeLines("```{r}\nx <- 1\n```", setup)
	split_markdown(md, output_dir = file.path(tmp, "out"), qmd = "embed", setup = setup)
	expect_identical(readLines(file.path(tmp, "out", "index.qmd"))[6], "{{< include ../_setup.qmd >}}")
	expect_identical(readLines(file.path(tmp, "out", "b", "index.qmd"))[6], "{{< include ../../_setup.qmd >}}")
})

test_that("setup errors with qmd = 'none', a missing file or the wrong type", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines(c("# A", "a"), md)
	setup <- file.path(tmp, "setup.R")
	writeLines("x <- 1", setup)
	expect_error(split_markdown(md, setup = setup), "needs", class = "knittogether_error")
	expect_error(
		split_markdown(md, qmd = "separate", setup = file.path(tmp, "nope.R")),
		"not found",
		class = "knittogether_error"
	)
	txt <- file.path(tmp, "setup.txt")
	file.create(txt)
	expect_error(split_markdown(md, qmd = "separate", setup = txt), "must be an", class = "knittogether_error")
})

# Re-running ----
test_that("a renamed heading removes the old page's generated files", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	out <- file.path(tmp, "out")
	writeLines(c("# Summary", "s", "# Old name", "x", "# Kept", "k"), md)
	split_markdown(md, output_dir = out, qmd = "separate")
	writeLines("user notes", file.path(out, "kept", "notes.txt"))
	expect_true(dir.exists(file.path(out, "old-name")))

	writeLines(c("# Summary", "s", "# New name", "x", "# Kept", "k"), md)
	expect_message(split_markdown(md, output_dir = out, qmd = "separate"), "no longer a page")
	expect_false(dir.exists(file.path(out, "old-name")))
	expect_true(file.exists(file.path(out, "new-name", "index.qmd")))
	expect_identical(readLines(file.path(out, ".knittogether-split")), c("new-name", "kept"))
})

test_that("an old page folder holding other files is kept, with a warning", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	out <- file.path(tmp, "out")
	writeLines(c("# Summary", "s", "# Old", "x"), md)
	split_markdown(md, output_dir = out, qmd = "separate")
	writeLines("mine", file.path(out, "old", "notes.txt"))

	writeLines(c("# Summary", "s", "# New", "x"), md)
	expect_warning(split_markdown(md, output_dir = out, qmd = "separate"), "other files")
	expect_identical(list.files(file.path(out, "old")), "notes.txt")
})

test_that("overwrite = FALSE stops before writing anything", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	out <- file.path(tmp, "out")
	writeLines(c("# A", "a", "# B", "b"), md)
	dir.create(file.path(out, "b"), recursive = TRUE)
	writeLines("existing", file.path(out, "b", "index.qmd"))
	expect_error(
		split_markdown(md, output_dir = out, qmd = "separate", overwrite = FALSE),
		"already exists",
		class = "knittogether_error"
	)
	expect_false(file.exists(file.path(out, "index.qmd")))
	expect_identical(readLines(file.path(out, "b", "index.qmd")), "existing")
})
