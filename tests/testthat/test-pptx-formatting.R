test_that("slide_break() returns '---' for PowerPoint output, and NULL for anything else", {
	local_mocked_bindings(.pandoc_to = function(fmt) fmt == "pptx")
	expect_s3_class(slide_break(), "knit_asis")
	expect_identical(as.character(slide_break()), "---")
	local_mocked_bindings(.pandoc_to = function(fmt) fmt == "docx")
	expect_null(slide_break())
	local_mocked_bindings(.pandoc_to = function(fmt) FALSE)
	expect_null(slide_break())
})

# insert_slide_break ----------------------------------------------------------

test_that("insert_slide_break() returns text unchanged when below limit", {
	txt <- "Short text."
	expect_identical(insert_slide_break(txt, limit = 50), txt)
})

test_that("insert_slide_break() breaks at a sentence that fits, otherwise at a word", {
	txt <- "This is sentence one. This is sentence two."
	split_at <- function(limit) {
		trimws(strsplit(insert_slide_break(txt, limit = limit, break_fun = function() "---"), "\n\n---\n\n")[[1]])
	}
	# The first sentence (21 characters) fits within 22
	expect_identical(split_at(22), c("This is sentence one.", "This is sentence two."))
	# It doesn't fit within 20, so the break falls back to the last word that does
	expect_identical(split_at(20), c("This is sentence", "one. This is sentence two."))
})

test_that("insert_slide_break() prefers the last sentence end to a later space", {
	txt <- paste("This first sentence ends here.", paste(rep("word", 40), collapse = " "))
	out <- insert_slide_break(txt, limit = 100, break_fun = function() "---")
	expect_identical(strsplit(out, "\n\n---\n\n", fixed = TRUE)[[1]][1], "This first sentence ends here.")
})

test_that("insert_slide_break() doesn't split a decimal number or a URL", {
	txt <- paste("Costs rose by 3.5 percent at example.com/a.b overall", strrep("x ", 30))
	out <- insert_slide_break(txt, limit = 40, break_fun = function() "---")
	expect_match(out, "3.5 percent", fixed = TRUE)
	expect_match(out, "example.com/a.b", fixed = TRUE)
})

test_that("insert_slide_break() never breaks inside a code block, nor at a comment in one", {
	code <- c("```{r}", "# comment", "x <- 1. ", "y <- 2", "```")
	# The limit falls inside the code: break before it
	txt <- paste(c("Intro", "", code, "", "After."), collapse = "\n")
	out <- insert_slide_break(txt, limit = 20, break_fun = function() "---")
	expect_identical(out, paste(c("Intro", "", "---", "", code, "", "After."), collapse = "\n"))

	# The text starts with the code: break after it, so the prose after it can still be split
	txt <- paste(c(code, "", strrep("word ", 30)), collapse = "\n")
	out <- auto_slide_break(txt, limit = 40, break_fun = function() "---")
	expect_true(startsWith(out, paste(c(code, "", "---", "", "word"), collapse = "\n")))
})

test_that("insert_slide_break() prefers non-slide headings (###) to sentence, paragraph and word breaks", {
	txt <- paste0(
		"First sentence ends here. ",
		"Then some more words to create space. ",
		"\n\n",
		"More filler text here.\n",
		"### NonSlideHeader\n",
		"A short sentence. ",
		"Some more text continues after the heading."
	)

	out <- insert_slide_break(txt, limit = 110, break_fun = function() "---", slide_levels = c(1, 2))
	expect_identical(
		out,
		paste0(
			"First sentence ends here. Then some more words to create space. \n\nMore filler text here.\n",
			"\n\n---\n\n",
			"### NonSlideHeader\nA short sentence. Some more text continues after the heading."
		)
	)
})

test_that("insert_slide_break() treats slide-level headings as natural breaks", {
	txt <- "Intro text\n# Slide\nMore text"
	out <- insert_slide_break(txt, limit = 20, break_fun = function() "---", slide_levels = 1)
	expect_identical(out, "Intro text\n\n\n---\n\n# Slide\nMore text")
})

# auto_slide_break ------------------------------------------------------------

test_that("auto_slide_break() makes every slide fit the limit, losing no text and adding no empty slides", {
	# A heading at the start of the text, or of a slide, can't be broken before. These once made it loop forever.
	setTimeLimit(elapsed = 10, transient = TRUE)
	on.exit(setTimeLimit(elapsed = Inf), add = TRUE)

	texts <- list(
		paste(rep("Sentence. ", 20), collapse = ""),
		paste0("## Title\n\n", strrep("word ", 40)),
		paste0("### Sub\n\n", strrep("word ", 40)),
		paste0(
			"Intro paragraph with a few words in it.\n\n",
			"### Part one\n\n",
			strrep("Some text here. ", 6),
			"\n\n```{r}\nx <- 1\n```\n\n",
			"## Part two\n\n",
			strrep("More words follow ", 8)
		)
	)
	squash <- function(x) trimws(gsub("\\s+", " ", x))
	for (txt in texts) {
		out <- auto_slide_break(txt, limit = 60, break_fun = function() "---")
		slides <- strsplit(out, "\n\n---\n\n", fixed = TRUE)[[1]]
		expect_gt(length(slides), 1)
		expect_true(all(nchar(slides) <= 60))
		expect_true(all(nzchar(trimws(slides))))
		expect_identical(squash(paste(slides, collapse = " ")), squash(txt))
	}
})

test_that("auto_slide_break() still breaks before a later slide-level heading", {
	txt <- paste0(strrep("a ", 10), "\n\n## Next\n\n", strrep("b ", 10))
	out <- auto_slide_break(txt, limit = 30, break_fun = function() "---")
	expect_match(out, "\n\n---\n\n## Next", fixed = TRUE)
})

test_that("slide break helpers leave text alone outside PowerPoint", {
	local_mocked_bindings(.pandoc_to = function(fmt) fmt == "docx")
	txt <- paste(rep("A sentence of text.", 60), collapse = " ")
	expect_identical(insert_slide_break(txt, limit = 100), txt)
	expect_identical(auto_slide_break(txt, limit = 100), txt)
})

# Column helpers --------------------------------------------------------------

test_that("pptx_col_start/break/end return text for PowerPoint", {
	local_mocked_bindings(.pandoc_to = function(fmt) fmt == "pptx")
	expect_identical(as.character(pptx_col_start(40)), ":::: columns\n::: {.column width='40%'}")
	expect_identical(as.character(pptx_col_break(60)), ":::\n::: {.column width='60%'}")
	expect_identical(as.character(pptx_col_end()), ":::\n::::")
})

test_that("pptx_col_* return NULL outside PowerPoint (no output)", {
	for (fmt in c("docx", "html")) {
		local_mocked_bindings(.pandoc_to = function(f) f == fmt)
		expect_null(pptx_col_start(40))
		expect_null(pptx_col_break(60))
		expect_null(pptx_col_end())
	}
})

# Backgrounds -----------------------------------------------------------------

test_that(".compose_attr_with_bg() adds, appends, replaces or keeps the background", {
	expect_identical(.compose_attr_with_bg("", "path/bg.png"), "background-image='path/bg.png'")
	# A path with an apostrophe is double-quoted, so the apostrophe doesn't end the value
	expect_identical(.compose_attr_with_bg("", "Team's/bg.png"), "background-image=\"Team's/bg.png\"")
	expect_identical(.compose_attr_with_bg("size=large", "img/bg.png"), "size=large background-image='img/bg.png'")
	expect_identical(
		.compose_attr_with_bg("background-image='old.png' size=large", "new.png", overwrite = TRUE),
		"background-image='new.png' size=large"
	)
	expect_identical(
		.compose_attr_with_bg("background-image='old.png'", "new.png", overwrite = FALSE),
		"background-image='old.png'"
	)
})

test_that(".find_background() needs exactly one image with the name, whatever its extension", {
	dir <- withr::local_tempdir()
	file.create(file.path(dir, c("red.png", "blue.png", "blue.jpg")))
	expect_identical(.find_background(dir, c("level1", "red")), file.path(dir, "red.png"))
	expect_error(.find_background(dir, "green"), "No matching background", class = "knittogether_error")
	expect_error(.find_background(dir, "blue"), "More than one background", class = "knittogether_error")
})

# pptx_section_slide ----------------------------------------------------------

test_that("pptx_section_slide() writes a heading with the named background, or one named after the level", {
	dir <- withr::local_tempdir()
	file.create(file.path(dir, c("level1.png", "blue.png")))
	local_mocked_bindings(.pandoc_to = function(fmt) fmt == "pptx")

	# .asis_output() prints its content when coerced to character
	expect_identical(
		as.character(pptx_section_slide("Intro", bg_dir = dir, bg = "blue")),
		paste0("# Intro {background-image='", file.path(dir, "blue.png"), "'}")
	)
	expect_identical(
		as.character(pptx_section_slide("Intro", bg_dir = dir)),
		paste0("# Intro {background-image='", file.path(dir, "level1.png"), "'}")
	)
})

test_that("pptx_section_slide() writes a plain heading in other formats, or nothing with include_html = FALSE", {
	local_mocked_bindings(.pandoc_to = function(fmt) FALSE)
	expect_identical(as.character(pptx_section_slide("HTML Header", bg_dir = tempdir(), level = 2)), "## HTML Header")
	expect_null(expect_invisible(pptx_section_slide("Hidden", bg_dir = tempdir(), include_html = FALSE)))
})

test_that("pptx_section_slide() rejects a level that isn't 1 to 6", {
	expect_error(pptx_section_slide(level = 7, title = "x", bg_dir = "."), class = "knittogether_error")
	expect_error(pptx_section_slide(level = 1.5, title = "x", bg_dir = "."), class = "knittogether_error")
})

# add_pptx_backgrounds_to_headers --------------------------------------------

test_that("add_pptx_backgrounds_to_headers() adds the background to headings of the chosen levels only", {
	dir <- withr::local_tempdir()
	file.create(file.path(dir, "blue.png"))
	bg <- paste0("background-image='", file.path(dir, "blue.png"), "'")
	txt <- paste(
		c(
			"---",
			"title: Test",
			"---",
			"# Title",
			"Paragraph",
			"## Subtitle",
			# Attributes the heading has already, such as an id that links point to, are kept
			"# Results {#results .wide}",
			"",
			"```{r}",
			"# comment",
			"```",
			""
		),
		collapse = "\n"
	)

	out <- add_pptx_backgrounds_to_headers(txt, levels = 1, bg = "blue", bg_dir = dir)
	expect_identical(
		out,
		paste(
			c(
				"---",
				"title: Test",
				"---",
				paste0("# Title {", bg, "}"),
				"Paragraph",
				"## Subtitle",
				paste0("# Results {#results .wide ", bg, "}"),
				"",
				"```{r}",
				"# comment",
				"```",
				""
			),
			collapse = "\n"
		)
	)
})

test_that("add_pptx_backgrounds_to_headers() checks its arguments", {
	dir <- withr::local_tempdir()
	file.create(file.path(dir, "red.png"))
	expect_error(add_pptx_backgrounds_to_headers("# Title", bg = "blue", bg_dir = dir), "No matching background")
	# A missing bg gets a message of its own, as a missing bg_dir does
	expect_error(
		add_pptx_backgrounds_to_headers("# Title", bg_dir = dir),
		"must be a single string",
		class = "knittogether_error"
	)
	expect_error(add_pptx_backgrounds_to_headers("# Title", bg = "blue"), "bg_dir", class = "knittogether_error")
})

# Rendered to PowerPoint ------------------------------------------------------

test_that("slide breaks and columns give the slides they should in a PowerPoint rendered by Quarto", {
	skip_on_cran()
	skip_if_not_installed("quarto")
	skip_if(is.null(.quarto_bin()), "Quarto not installed")
	.local_quarto_path()
	tmp <- withr::local_tempdir()
	withr::local_dir(tmp)

	# The document is knitted in a new R session, which loads this copy of the package: the source while developing,
	# the installed package under R CMD check
	pkg <- find.package("knittogether")
	load_line <- if (length(list.files(file.path(pkg, "R"), "\\.R$"))) {
		sprintf("pkgload::load_all(%s, quiet = TRUE)", deparse(pkg))
	} else {
		sprintf("library(knittogether, lib.loc = %s)", deparse(dirname(pkg)))
	}
	writeLines(
		c(
			"---",
			"format: pptx",
			"---",
			"",
			"```{r}",
			"#| include: false",
			load_line,
			"```",
			"",
			"## Columns",
			"",
			"`r pptx_col_start(40)`",
			"",
			"Left side",
			"",
			"`r pptx_col_break(60)`",
			"",
			"Right side",
			"",
			"`r pptx_col_end()`",
			"",
			"## Split",
			"",
			"Before the break",
			"",
			"`r slide_break()`",
			"",
			"After the break",
			"",
			"## Auto",
			"",
			"```{r}",
			"#| echo: false",
			"#| output: asis",
			"cat(auto_slide_break(paste(rep('A sentence of text.', 30), collapse = ' '), limit = 200))",
			"```"
		),
		"slides.qmd"
	)
	quarto::quarto_render("slides.qmd", quiet = TRUE)

	# The text of each slide, in order
	files <- utils::unzip("slides.pptx", list = TRUE)$Name
	slides <- grep("^ppt/slides/slide[0-9]+\\.xml$", files, value = TRUE)
	slides <- slides[order(as.integer(gsub("\\D", "", slides)))]
	utils::unzip("slides.pptx", files = slides, exdir = "x")
	text <- vapply(
		slides,
		function(s) {
			xml <- paste(readLines(file.path("x", s), warn = FALSE, encoding = "UTF-8"), collapse = "")
			paste(regmatches(xml, gregexpr("(?<=<a:t>)[^<]*", xml, perl = TRUE))[[1]], collapse = " ")
		},
		"",
		USE.NAMES = FALSE
	)

	# Both columns are on one slide
	expect_identical(sum(grepl("Left side", text) & grepl("Right side", text)), 1L)
	# slide_break() starts a new slide
	before <- which(grepl("Before the break", text))
	expect_length(before, 1L)
	expect_identical(which(grepl("After the break", text)), before + 1L)
	# auto_slide_break() spreads the 30 sentences, about 600 characters, over slides of up to 200
	auto <- text[grepl("A sentence of text.", text, fixed = TRUE)]
	expect_gte(length(auto), 3L)
	expect_identical(sum(lengths(regmatches(auto, gregexpr("A sentence of text.", auto, fixed = TRUE)))), 30L)
})
