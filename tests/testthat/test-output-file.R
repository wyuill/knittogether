test_that("clean_markdown() writes to markdown_output, leaving the input, and warns when it writes over one", {
	tmp <- withr::local_tempdir()
	input <- file.path(tmp, "in.md")
	output <- file.path(tmp, "out.md")
	writeLines("Text [placeholder_a]{custom-style=\"PlaceholderMarker\"} end", input)

	expect_no_warning(clean_markdown(input, markdown_output = output))
	expect_identical(readLines(input), "Text [placeholder_a]{custom-style=\"PlaceholderMarker\"} end")
	expect_identical(readLines(output), "Text placeholder_a end")

	writeLines("old", output)
	expect_warning(clean_markdown(input, markdown_output = output), "written over", class = "knittogether_overwrite")
	expect_identical(readLines(output), "Text placeholder_a end")
	# Writing in place is what happens every round, so it isn't warned about
	expect_no_warning(clean_markdown(input))
	expect_no_warning(clean_markdown(input, markdown_output = input))
})

test_that("replace_placeholders() writes to markdown_output, leaving the input, and warns when it writes over one", {
	tmp <- withr::local_tempdir()
	input <- file.path(tmp, "in.md")
	output <- file.path(tmp, "filled.md")
	writeLines("Total: placeholder_total", input)
	fill <- function() {
		replace_placeholders(
			input,
			code_content = list(total = "42"),
			draft_mode = FALSE,
			markdown_output = output
		)
	}

	expect_no_warning(fill())
	expect_identical(readLines(input), "Total: placeholder_total")
	expect_identical(readLines(output), "Total: 42")

	writeLines("old", output)
	expect_warning(fill(), "written over", class = "knittogether_overwrite")
	expect_identical(readLines(output), "Total: 42")
})

test_that("timestamped_path() output files never warn", {
	tmp <- withr::local_tempdir()
	input <- file.path(tmp, "in.md")
	writeLines("Total: placeholder_total", input)
	out <- timestamped_path(file.path(tmp, "filled.md"))
	expect_no_warning(clean_markdown(input, markdown_output = out))
	expect_no_warning(clean_markdown(input, markdown_output = timestamped_path(file.path(tmp, "filled.md"))))
})
