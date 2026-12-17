# Helpers ----

# Create a DOCX from Markdown using pandoc
make_docx_from_md <- function(md_text, target_docx) {
	md_file <- tempfile(fileext = ".md")
	writeLines(md_text, md_file)
	pandoc::pandoc_run(c(shQuote(md_file), "-f", "markdown", "-t", "docx", "-o", shQuote(target_docx)))
	target_docx
}

# Create a DOCX containing an embedded image
make_docx_with_image <- function(target_docx) {
	img <- tempfile(fileext = ".png")
	png(img, width = 200, height = 200)
	plot(1, main = "Test image")
	dev.off()

	md <- c("# Document with image", "", "Here is an embedded image:", "", sprintf("![](%s)", img))
	make_docx_from_md(md, target_docx)
}

# Create a PPTX from Markdown using pandoc
make_pptx_from_md <- function(md_text, target_pptx) {
	md_file <- tempfile(fileext = ".md")
	writeLines(md_text, md_file)
	pandoc::pandoc_run(c(shQuote(md_file), "-f", "markdown", "-t", "pptx", "-o", shQuote(target_pptx)))
	target_pptx
}

skip_if_no_pandoc <- function() {
	testthat::skip_if_not(pandoc::pandoc_available(), "Pandoc not available")
}

skip_if_pandoc_too_old <- function() {
	skip_if_no_pandoc()
	testthat::skip_if(
		pandoc::pandoc_version() < .pandoc_min_version(),
		"Pandoc < 3.8.3 does not support reliable PPTX conversion"
	)
}

# Errors (no Pandoc needed) ----

test_that("convert errors when input file does not exist", {
	tmp <- withr::local_tempdir()
	expect_error(
		convert_markdown(input_file = file.path(tmp, "missing.docx"), markdown_file = file.path(tmp, "out.md")),
		"File not found",
		class = "knittogether_error"
	)
})

test_that("convert errors for unsupported extension", {
	tmp <- withr::local_tempdir()
	input <- file.path(tmp, "not_supported.txt")
	writeLines("hello", input)

	expect_error(
		convert_markdown(input_file = input, markdown_file = file.path(tmp, "out.md")),
		"must be a .docx or .pptx",
		class = "knittogether_error"
	)
})

# Word ----

test_that("convert returns an invisible named list and writes the markdown", {
	skip_if_no_pandoc()
	tmp <- withr::local_tempdir()
	input <- file.path(tmp, "shape.docx")
	output <- file.path(tmp, "shape.md")
	make_docx_from_md("Hello **world**", input)

	result <- expect_invisible(convert_markdown(input_file = input, markdown_file = output, media_base_dir = NULL))

	expect_named(result, c("markdown_file", "media_dir"))
	expect_identical(result$markdown_file, output)
	expect_null(result$media_dir)
	expect_match(paste(readLines(output), collapse = " "), "Hello **world**", fixed = TRUE)
})

test_that("convert works when the file names contain spaces", {
	skip_if_no_pandoc()
	tmp <- withr::local_tempdir()
	dir.create(file.path(tmp, "my drafts"))
	input <- file.path(tmp, "my drafts", "Draft report v2.docx")
	output <- file.path(tmp, "my drafts", "draft report.md")
	make_docx_from_md("Hello **world**", input)

	convert_markdown(input_file = input, markdown_file = output, media_base_dir = NULL)
	expect_match(paste(readLines(output), collapse = " "), "Hello")
})

test_that("media extraction works with a DOCX containing embedded images", {
	skip_if_no_pandoc()
	tmp <- withr::local_tempdir()
	input <- file.path(tmp, "with_media.docx")
	output <- file.path(tmp, "with_media.md")
	make_docx_with_image(input)

	res <- convert_markdown(input_file = input, markdown_file = output, media_base_dir = tmp)

	media_dir <- file.path(tmp, "media")
	expect_true(length(list.files(media_dir, recursive = TRUE)) >= 1)
	expect_equal(normalizePath(res$media_dir, mustWork = FALSE), normalizePath(media_dir, mustWork = FALSE))
})

test_that("pandoc_args reach pandoc", {
	skip_if_no_pandoc()
	tmp <- withr::local_tempdir()
	input <- file.path(tmp, "args.docx")
	long <- paste(rep("word", 40), collapse = " ")
	make_docx_from_md(long, input)

	wrapped <- file.path(tmp, "wrapped.md")
	convert_markdown(input_file = input, markdown_file = wrapped)
	expect_gt(length(readLines(wrapped)), 1)

	unwrapped <- file.path(tmp, "unwrapped.md")
	convert_markdown(input_file = input, markdown_file = unwrapped, pandoc_args = "--wrap=none")
	expect_identical(readLines(unwrapped), long)
})

# PowerPoint ----

test_that("convert creates a markdown file from pptx", {
	skip_if_pandoc_too_old()
	tmp <- withr::local_tempdir()
	input <- file.path(tmp, "simple.pptx")
	output <- file.path(tmp, "simple_from_pptx.md")
	make_pptx_from_md("Hello **slides**", input)

	res <- convert_markdown(input_file = input, markdown_file = output, media_base_dir = NULL)

	expect_match(paste(readLines(output), collapse = " "), "slides")
	expect_null(res$media_dir)
})

test_that("media extraction works with a PPTX containing embedded images", {
	skip_if_pandoc_too_old()
	tmp <- withr::local_tempdir()

	img <- file.path(tmp, "image.png")
	png(img, width = 200, height = 200)
	plot(1, main = "Test image")
	dev.off()

	writeLines(
		c("# Slide with image", "", "Here is an embedded image:", "", "![alt text](image.png)"),
		file.path(tmp, "slide.md")
	)
	withr::with_dir(tmp, pandoc::pandoc_run(c("slide.md", "-f", "markdown", "-t", "pptx", "-o", "with_media.pptx")))

	res <- convert_markdown(
		input_file = file.path(tmp, "with_media.pptx"),
		markdown_file = file.path(tmp, "with_media_from_pptx.md"),
		media_base_dir = tmp
	)

	expect_true(length(list.files(res$media_dir, recursive = TRUE)) >= 1)
})
