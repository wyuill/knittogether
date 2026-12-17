test_that("clean_markdown() writes to output_file, leaving the input, and won't replace it with overwrite = FALSE", {
	tmp <- withr::local_tempdir()
	input <- file.path(tmp, "in.md")
	output <- file.path(tmp, "out.md")
	writeLines("Text [placeholder_a]{custom-style=\"PlaceholderMarker\"} end", input)

	clean_markdown(input, output_file = output)
	expect_identical(readLines(input), "Text [placeholder_a]{custom-style=\"PlaceholderMarker\"} end")
	expect_identical(readLines(output), "Text placeholder_a end")

	writeLines("keep me", output)
	expect_error(
		clean_markdown(input, output_file = output, overwrite = FALSE),
		"overwrite = FALSE",
		class = "knittogether_error"
	)
	expect_identical(readLines(output), "keep me")
})

test_that("replace_placeholders() writes to output_file, leaving the input, and won't replace it if told not to", {
	tmp <- withr::local_tempdir()
	input <- file.path(tmp, "in.md")
	output <- file.path(tmp, "filled.md")
	writeLines("Total: placeholder_total", input)
	fill <- function(overwrite = TRUE) {
		replace_placeholders(
			input,
			code_content = list(total = "42"),
			draft_mode = FALSE,
			marker_mode = "off",
			output_file = output,
			overwrite = overwrite
		)
	}

	fill()
	expect_identical(readLines(input), "Total: placeholder_total")
	expect_identical(readLines(output), "Total: 42")

	writeLines("keep me", output)
	expect_error(fill(overwrite = FALSE), "overwrite = FALSE", class = "knittogether_error")
	expect_identical(readLines(output), "keep me")
})

test_that("convert_markdown() with overwrite = FALSE refuses an existing markdown file before running pandoc", {
	tmp <- withr::local_tempdir()
	input <- file.path(tmp, "draft.docx")
	md <- file.path(tmp, "draft.md")
	writeLines("dummy", input)
	writeLines("keep me", md)

	expect_error(
		convert_markdown(input, markdown_file = md, overwrite = FALSE),
		"overwrite = FALSE",
		class = "knittogether_error"
	)
	expect_identical(readLines(md), "keep me")
})
