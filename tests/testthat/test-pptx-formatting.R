test_that("slide_break() returns '---' for PowerPoint output", {
	local_mocked_bindings(.pandoc_to = function(fmt) fmt == "pptx")
	expect_equal(slide_break(), "---")
})

test_that("slide_break() returns NULL for Word and HTML output", {
	local_mocked_bindings(.pandoc_to = function(fmt) fmt == "docx")
	expect_null(slide_break())
	local_mocked_bindings(.pandoc_to = function(fmt) FALSE)
	expect_null(slide_break())
})

# insert_slide_break ----------------------------------------------------------

test_that("insert_slide_break() returns text unchanged when below limit", {
	txt <- "Short text."
	expect_equal(insert_slide_break(txt, limit = 50), txt)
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

test_that("insert_slide_break() never breaks inside a code block", {
	code <- c("```{r}", "x <- 1. ", "y <- 2", "z <- 3", "```")
	# The limit falls inside the code: break before it
	txt <- paste(c("Intro", "", code, "", "After."), collapse = "\n")
	out <- insert_slide_break(txt, limit = 20, break_fun = function() "---")
	expect_match(out, "Intro\n\n---\n\n```{r}\nx <- 1. \ny <- 2\nz <- 3\n```", fixed = TRUE)

	# The text starts with the code: break after it, so the prose after it can still be split
	txt <- paste(c(code, "", strrep("word ", 30)), collapse = "\n")
	out <- auto_slide_break(txt, limit = 20, break_fun = function() "---")
	expect_true(startsWith(out, paste(code, collapse = "\n")))
	expect_match(out, "```\n\n---\n\nword", fixed = TRUE)
})

test_that("insert_slide_break() prefers non-slide headers (###) over sentence/paragraph/word breaks", {
	txt <- paste0(
		"First sentence ends here. ", # sentence boundary
		"Then some more words to create space. ",
		"\n\n", # paragraph break
		"More filler text here.\n",
		"### NonSlideHeader\n", # the header break
		"A short sentence. ", # sentence boundary
		"Some more text continues after the heading."
	)

	out <- insert_slide_break(txt, limit = 110, break_fun = function() "---", slide_levels = c(1, 2))
	parts <- strsplit(out, "\\n\\n---\\n\\n")[[1]]

	expect_equal(length(parts), 2)
	expect_true(grepl("More filler text here\\.$", trimws(parts[1])))
	expect_true(grepl("^### NonSlideHeader", trimws(parts[2])))
})

test_that("insert_slide_break() treats slide-level headers as natural breaks", {
	txt <- "Intro text\n# Slide\nMore text"
	out <- insert_slide_break(txt, limit = 20, break_fun = function() "---", slide_levels = c(1))
	expect_true(grepl("\\n\\n---\\n\\n# Slide", out))
})

# auto_slide_break ------------------------------------------------------------

test_that("auto_slide_break() repeatedly applies insert_slide_break()", {
	txt <- paste(rep("Sentence. ", 20), collapse = "")
	out <- auto_slide_break(txt, limit = 60, break_fun = function() "---")
	expect_true(length(gregexpr("\\n\\n---\\n\\n", out)[[1]]) > 1)
})

test_that("auto_slide_break() terminates when a segment starts with a slide-level header", {
	txt <- paste0("## Title\n\n", strrep("word ", 40))
	setTimeLimit(elapsed = 10, transient = TRUE)
	on.exit(setTimeLimit(elapsed = Inf), add = TRUE)
	out <- auto_slide_break(txt, limit = 60, break_fun = function() "---")
	segs <- strsplit(out, "\n\n---\n\n", fixed = TRUE)[[1]]
	expect_true(length(segs) > 1)
	expect_false(any(segs == ""))
	expect_true(startsWith(out, "## Title"))
})

test_that("auto_slide_break() terminates when a segment starts with a non-slide header", {
	txt <- paste0("### Sub\n\n", strrep("word ", 40))
	setTimeLimit(elapsed = 10, transient = TRUE)
	on.exit(setTimeLimit(elapsed = Inf), add = TRUE)
	out <- auto_slide_break(txt, limit = 60, break_fun = function() "---")
	expect_false(any(strsplit(out, "\n\n---\n\n", fixed = TRUE)[[1]] == ""))
})

test_that("insert_slide_break() never breaks before a header at position 1", {
	txt <- paste0("## Title\n\n", strrep("word ", 40))
	out <- insert_slide_break(txt, limit = 60, break_fun = function() "---")
	expect_false(startsWith(out, "\n\n---"))
	expect_true(startsWith(out, "## Title"))
})

test_that("auto_slide_break() still breaks before a later slide-level header", {
	txt <- paste0(strrep("a ", 10), "\n\n## Next\n\n", strrep("b ", 10))
	out <- auto_slide_break(txt, limit = 30, break_fun = function() "---")
	expect_match(out, "\n\n---\n\n## Next", fixed = TRUE)
})

# Column helpers --------------------------------------------------------------

test_that("pptx_col_start/break/end return text for PowerPoint", {
	local_mocked_bindings(.pandoc_to = function(fmt) fmt == "pptx")
	expect_equal(pptx_col_start(40), ":::: columns\n::: {.column width='40%'}")
	expect_equal(pptx_col_break(60), ":::\n::: {.column width='60%'}")
	expect_equal(pptx_col_end(), ":::\n::::")
})

test_that("pptx_col_* return NULL outside PowerPoint (no output)", {
	for (fmt in c("docx", "html")) {
		local_mocked_bindings(.pandoc_to = function(f) f == fmt)
		expect_null(pptx_col_start(40))
		expect_null(pptx_col_break(60))
		expect_null(pptx_col_end())
	}
})

# .compose_attr_with_bg -------------------------------------------------------

test_that(".compose_attr_with_bg() adds, appends, replaces or keeps the background", {
	expect_equal(.compose_attr_with_bg("", "path/bg.png"), "background-image='path/bg.png'")
	expect_equal(.compose_attr_with_bg("size=large", "img/bg.png"), "size=large background-image='img/bg.png'")
	replaced <- .compose_attr_with_bg("background-image='old.png' size=large", "new.png", overwrite = TRUE)
	expect_match(replaced, "background-image='new.png'")
	expect_no_match(replaced, "old.png", fixed = TRUE)
	expect_equal(
		.compose_attr_with_bg("background-image='old.png'", "new.png", overwrite = FALSE),
		"background-image='old.png'"
	)
})

# pptx_section_slide ----------------------------------------------------------

test_that("pptx_section_slide() selects correct background file and emits PPTX header", {
	dir <- withr::local_tempdir()
	file.create(file.path(dir, "blue.png"))

	local_mocked_bindings(.pandoc_to = function(fmt) fmt == "pptx", is_html = function() FALSE)

	out <- pptx_section_slide(level = 1, title = "Intro", bg = "blue", bg_dir = dir)

	# .asis_output() prints its content when coerced to character
	out_chr <- as.character(out)
	expect_match(out_chr, "^# Intro \\{background-image='")
	expect_match(out_chr, "blue\\.png'\\}$")
})

test_that("pptx_section_slide() uses bg over a level-named background", {
	dir <- withr::local_tempdir()
	file.create(file.path(dir, c("level1.png", "blue.png")))
	local_mocked_bindings(.pandoc_to = function(fmt) fmt == "pptx", is_html = function() FALSE)

	expect_match(as.character(pptx_section_slide(1, "Intro", bg = "blue", bg_dir = dir)), "blue.png", fixed = TRUE)
	expect_match(as.character(pptx_section_slide(1, "Intro", bg_dir = dir)), "level1.png", fixed = TRUE)
})

test_that("pptx_section_slide() errors when no match", {
	dir <- withr::local_tempdir()
	file.create(file.path(dir, "red.png"))

	local_mocked_bindings(.pandoc_to = function(fmt) fmt == "pptx", is_html = function() FALSE)

	expect_error(
		pptx_section_slide(1, "Title", bg = "blue", bg_dir = dir),
		"No matching background",
		class = "knittogether_error"
	)
})

test_that("pptx_section_slide() errors when more than one background matches", {
	dir <- withr::local_tempdir()
	file.create(file.path(dir, c("blue.png", "blue.jpg")))
	local_mocked_bindings(.pandoc_to = function(fmt) fmt == "pptx", is_html = function() FALSE)
	expect_error(
		pptx_section_slide(1, "Title", bg = "blue", bg_dir = dir),
		"More than one background",
		class = "knittogether_error"
	)
})

test_that("pptx_section_slide() emits plain header for HTML when include_html=TRUE", {
	local_mocked_bindings(.pandoc_to = function(fmt) FALSE, is_html = function() TRUE)
	out <- pptx_section_slide(level = 2, title = "HTML Header", bg_dir = tempdir())
	expect_match(as.character(out), "^## HTML Header$")
})

test_that("pptx_section_slide() emits nothing for HTML when include_html=FALSE", {
	local_mocked_bindings(.pandoc_to = function(fmt) FALSE, is_html = function() TRUE)
	expect_null(expect_invisible(pptx_section_slide(1, "Hidden", include_html = FALSE, bg_dir = tempdir())))
})

# add_pptx_backgrounds_to_headers --------------------------------------------

test_that("add_pptx_backgrounds_to_headers() applies backgrounds to selected levels", {
	dir <- withr::local_tempdir()
	file.create(file.path(dir, "blue.png"))

	txt <- "# Title\nParagraph\n## Subtitle\nMore text"
	out <- add_pptx_backgrounds_to_headers(text = txt, levels = c(1), bg = "blue", bg_dir = dir)

	# Only level-1 should be updated
	lines <- strsplit(out, "\n")[[1]]
	expect_match(lines[1], "^# Title \\{background-image=")
	expect_false(grepl("\\{background-image=", lines[3]))
})

test_that("add_pptx_backgrounds_to_headers() preserves YAML", {
	dir <- withr::local_tempdir()
	file.create(file.path(dir, "blue.png"))

	txt <- "---\ntitle: Test\n---\n# Title"
	out <- add_pptx_backgrounds_to_headers(text = txt, levels = 1, bg = "blue", bg_dir = dir)

	yaml <- strsplit(out, "\n")[[1]][1:3]
	expect_false(any(grepl("background-image", yaml)))
})

test_that("add_pptx_backgrounds_to_headers() errors when bg name not found", {
	dir <- withr::local_tempdir()
	file.create(file.path(dir, "red.png"))

	txt <- "# Title"
	expect_error(
		add_pptx_backgrounds_to_headers(text = txt, levels = 1, bg = "blue", bg_dir = dir),
		"No matching background",
		class = "knittogether_error"
	)
})

# Headings inside code ----
test_that("insert_slide_break() does not break at a comment inside a code chunk", {
	txt <- paste0(strrep("a ", 10), "\n\n", "```{r}\n# comment\nx <- 1\n```\n\n", strrep("b ", 40))
	out <- insert_slide_break(txt, limit = 60, break_fun = function() "---")
	expect_no_match(out, "---\n\n# comment", fixed = TRUE)
	expect_match(out, "```{r}\n# comment", fixed = TRUE)
})

test_that("add_pptx_backgrounds_to_headers() skips # lines in code", {
	bg_dir <- withr::local_tempdir()
	file.create(file.path(bg_dir, "blue.png"))
	txt <- "# Real\n\n```{r}\n# comment\n```"

	out <- add_pptx_backgrounds_to_headers(txt, levels = 1, bg = "blue", bg_dir = bg_dir)
	lines <- strsplit(out, "\n", fixed = TRUE)[[1]]

	expect_match(lines[1], "^# Real {background-image=", fixed = FALSE, perl = TRUE)
	expect_identical(lines[4], "# comment")
})

test_that("slide break helpers leave text alone outside PowerPoint", {
	local_mocked_bindings(.pandoc_to = function(fmt) fmt == "docx")
	txt <- paste(rep("A sentence of text.", 60), collapse = " ")
	expect_identical(insert_slide_break(txt, limit = 100), txt)
	expect_identical(auto_slide_break(txt, limit = 100), txt)
})

test_that("add_pptx_backgrounds_to_headers() keeps a trailing line break", {
	dir <- withr::local_tempdir()
	file.create(file.path(dir, "blue.png"))
	out <- add_pptx_backgrounds_to_headers("# A\n\ntext\n", bg = "blue", bg_dir = dir)
	expect_true(endsWith(out, "text\n"))
})

test_that("pptx_section_slide() rejects a level that isn't 1 to 6", {
	expect_error(pptx_section_slide(level = 7, title = "x", bg_dir = "."), class = "knittogether_error")
	expect_error(pptx_section_slide(level = 1.5, title = "x", bg_dir = "."), class = "knittogether_error")
})
