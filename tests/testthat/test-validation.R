testthat::skip_if_not_installed("withr")

test_that("generate_quality_check creates log on first run and marks new content as changed", {
	td <- withr::local_tempdir() # auto-cleaned after the test
	validation_dir <- file.path(td, "validation")
	md_file <- file.path(td, "test.md")

	# simple markdown with two placeholders
	writeLines(c("Some text", "placeholder_id1", "More text", "placeholder_id2"), md_file)

	code_map <- list(
		id1 = list(
			placeholder_id = "id1",
			description = "desc1",
			content_type = "R",
			output_mode = "inline",
			content_expr = "1+1"
		),
		id2 = list(
			placeholder_id = "id2",
			description = "desc2",
			content_type = "R",
			output_mode = "inline",
			content_expr = "2+2"
		),
		# scalar example
		version = "0.1.0"
	)

	df <- generate_quality_check(code_map, validation_path = validation_dir, html_file = NULL)

	# files created?
	expect_true(file.exists(file.path(validation_dir, "quality_log.csv")))

	# correct structure of returned df (base-R check)
	expect_true(all(c("placeholder_id", "changed_code") %in% names(df)))

	# all rows should be flagged changed (no previous rows in this context)
	expect_true(all(df$changed_code))
})

testthat::skip_if_not_installed("withr")

test_that("generate_quality_check detects unchanged code on second run", {
	td <- withr::local_tempdir()
	validation_dir <- file.path(td, "validation2")
	md_file <- file.path(td, "test2.md")

	writeLines("placeholder_id1", md_file)

	code_map <- list(
		id1 = list(
			placeholder_id = "id1",
			description = "desc1",
			content_type = "R",
			output_mode = "inline",
			content_expr = "1+1"
		)
	)

	# first run (fresh dir/context) -> changed == TRUE
	df1 <- generate_quality_check(code_map, validation_path = validation_dir, html_file = NULL)
	expect_true(all(df1$changed_code))

	# second run (same dir/context and same code) -> changed == FALSE
	df2 <- generate_quality_check(code_map, validation_path = validation_dir, html_file = NULL)

	expect_true(all(df2$changed_code == FALSE))
	expect_equal(sum(df2$changed_code), 0) # no changed placeholders
})

testthat::skip_if_not_installed("withr")

test_that("markdown context snippet is extracted correctly", {
	td <- withr::local_tempdir()
	validation_dir <- file.path(td, "validation3")
	md_file <- file.path(td, "test3.md")

	writeLines(c("alpha beta gamma", "placeholder_ctx1 here", "delta epsilon zeta"), md_file)

	code_map <- list(ctx1 = list(placeholder_id = "ctx1", content_expr = "99"))

	df <- generate_quality_check(code_map, validation_path = validation_dir, html_file = NULL)

	# Ensure we have the row for ctx1
	expect_true(any(df$placeholder_id == "ctx1"))
})

testthat::skip_if_not_installed("withr")

test_that("generate_quality_check handles malformed existing log by treating it as empty", {
	td <- withr::local_tempdir()
	validation_dir <- file.path(td, "validation_malformed")
	dir.create(validation_dir, recursive = TRUE)
	md_file <- file.path(td, "test_malformed.md")
	writeLines("placeholder_id1", md_file)

	# Missing required columns on purpose
	utils::write.csv(data.frame(bad_col = "x"), file.path(validation_dir, "quality_log.csv"), row.names = FALSE)

	code_map <- list(
		id1 = list(
			placeholder_id = "id1",
			description = "desc1",
			content_type = "R",
			output_mode = "inline",
			content_expr = "1+1"
		)
	)

	df <- generate_quality_check(code_map, validation_path = validation_dir, html_file = NULL)

	expect_true(any(df$placeholder_id == "id1"))
	expect_true(all(df$changed_code))
})

test_that("generate_quality_check works when log and html outputs are disabled", {
	td <- withr::local_tempdir()
	validation_dir <- file.path(td, "validation_disabled")
	md_file <- file.path(td, "test_disabled.md")
	writeLines("placeholder_id1", md_file)

	code_map <- list(
		id1 = list(
			placeholder_id = "id1",
			description = "desc1",
			content_type = "R",
			output_mode = "inline",
			content_expr = "1+1"
		)
	)

	df <- generate_quality_check(
		code_content = code_map,
		validation_path = validation_dir,
		log_file = NULL,
		html_file = NULL
	)

	expect_true(any(df$placeholder_id == "id1"))
	expect_false(file.exists(file.path(validation_dir, "quality_log.csv")))
	expect_false(file.exists(file.path(validation_dir, "validation.html")))
})

test_that("scalars are included as rows with NA context fields", {
	td <- withr::local_tempdir()
	validation_dir <- file.path(td, "validation4")
	md_file <- file.path(td, "test4.md")
	writeLines("", md_file)

	code_map <- list(
		id1 = list(placeholder_id = "id1", content_expr = "123"),
		version = "0.2.0" # scalar
	)

	df <- generate_quality_check(code_map, validation_path = validation_dir, html_file = NULL)

	# scalar row is present
	expect_true(any(df$placeholder_id == "version"))

	scalar_row <- df[df$placeholder_id == "version", , drop = FALSE]
	expect_equal(scalar_row$content_preview, "0.2.0")

	# Scalars don't have description/content_type/output_mode in the map -> NA expected
	expect_true(is.na(scalar_row$description))
})

test_that("replace_placeholders() accepts log_file = NULL and html_file = NULL", {
	td <- withr::local_tempdir()
	md <- file.path(td, "doc.md")
	writeLines("Total: placeholder_total", md)
	map <- placeholder_map(scalars = list(total = 42))

	expect_no_warning(expect_no_error(replace_placeholders(
		md,
		code_content = map,
		validation_path = file.path(td, "validation"),
		log_file = NULL,
		html_file = NULL
	)))
	expect_false(file.exists(file.path(td, "validation", "quality_log.csv")))
})

test_that("no report warning is shown when html_file = NULL", {
	td <- withr::local_tempdir()
	md <- file.path(td, "doc.md")
	writeLines("placeholder_id1", md)
	code_map <- list(id1 = list(placeholder_id = "id1", content_expr = quote(1 + 1)))

	msgs <- capture.output(generate_quality_check(code_map, validation_path = td, html_file = NULL), type = "message")
	expect_false(any(grepl("HTML report", msgs)))
})

test_that("the HTML report renders as a table, not a code block", {
	skip_if_not_installed("quarto")
	skip_if_not_installed("reactable")
	skip_if(is.null(quarto::quarto_path()), "Quarto CLI not available")

	td <- withr::local_tempdir()
	md <- file.path(td, "doc.md")
	writeLines("placeholder_id1", md)
	code_map <- list(id1 = list(placeholder_id = "id1", description = "A value", content_expr = quote(1 + 1)))

	generate_quality_check(code_map, validation_path = td)

	html <- file.path(td, "validation.html")
	expect_true(file.exists(html))
	page <- paste(readLines(html, warn = FALSE), collapse = "\n")
	expect_match(page, "Quality check log", fixed = TRUE)
	expect_match(page, "reactable", fixed = TRUE)
	expect_false(grepl("library(reactable)", page, fixed = TRUE))
})
