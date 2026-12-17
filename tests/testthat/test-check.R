write_md <- function(lines) {
	md <- withr::local_tempfile(fileext = ".md", .local_envir = parent.frame())
	writeLines(lines, md)
	md
}

test_that("check_markers() finds nothing wrong with well-formed draft blocks", {
	md <- write_md(c(
		"Total: DRAFT_CONTENT_START",
		"[placeholder_total]{custom-style=\"PlaceholderMarker\"}",
		"`r 1 + 1`",
		"DRAFT_CONTENT_END",
		"",
		"DRAFT_CONTENT_START",
		"[placeholder_plot]{custom-style=\"PlaceholderMarker\"}",
		"```{r plot}",
		"plot(1:10)",
		"```",
		"DRAFT_CONTENT_END"
	))
	out <- suppressMessages(check_markers(md))
	expect_s3_class(out, "data.frame")
	expect_equal(nrow(out), 0)
	expect_named(out, c("line", "issue", "snippet"))
})

test_that("check_markers() reports each kind of problem with its line", {
	md <- write_md(c(
		"DRAFT_CONTENT_END", # 1: end without start
		"DRAFT_CONTENT_START", # 2: block with no placeholder
		"text only",
		"DRAFT_CONTENT_END",
		"DRAFT_CONTENT_START", # 5: start, then a nested start
		"placeholder_a",
		"DRAFT_CONTENT_START", # 7: nested start, reported at the start of its block (5)
		"DRAFT_CONTENT_END",
		"DRAFT_CONTENT_START", # 9: start without end
		"placeholder_b"
	))
	out <- suppressMessages(check_markers(md))
	expect_equal(out$line, c(1, 2, 5, 9))
	expect_equal(out$issue, c("end-without-start", "no-placeholder", "nested-start", "start-without-end"))
})

test_that("check_markers() uses the given prefix and markers", {
	md <- write_md(c("BEGIN", "knit_total", "END", "BEGIN", "placeholder_total", "END"))
	out <- suppressMessages(check_markers(
		md,
		placeholder_prefix = "knit_",
		draft_mode_prefix = "BEGIN",
		draft_mode_suffix = "END"
	))
	expect_equal(out$line, 4)
	expect_equal(out$issue, "no-placeholder")
})

test_that("check_markers() errors on a missing file", {
	expect_error(check_markers("no_such_file.md"), class = "knittogether_error")
})

test_that("diff_drafts() ignores draft blocks and shows the writer's changes", {
	skip_if_not_installed("diffobj")
	old <- write_md(c(
		"The total is DRAFT_CONTENT_START",
		"[placeholder_total]{custom-style=\"PlaceholderMarker\"}",
		"`r 1 + 1`",
		"DRAFT_CONTENT_END",
		"",
		"An unchanged paragraph."
	))
	new <- write_md(c(
		"The grand total is DRAFT_CONTENT_START",
		"[placeholder_total]{custom-style=\"PlaceholderMarker\"}",
		"VALUE_FORTY_TWO",
		"DRAFT_CONTENT_END",
		"",
		"An unchanged paragraph."
	))

	d <- diff_drafts(old, new, format = "raw")
	expect_s4_class(d, "Diff")
	txt <- paste(as.character(d), collapse = "\n")
	expect_match(txt, "grand total is placeholder_total")
	expect_false(grepl("VALUE_FORTY_TWO", txt, fixed = TRUE))
	expect_false(grepl("DRAFT_CONTENT", txt, fixed = TRUE))

	# With ignore_draft = FALSE the R output is compared too
	d_all <- diff_drafts(old, new, ignore_draft = FALSE, format = "raw")
	expect_match(paste(as.character(d_all), collapse = "\n"), "VALUE_FORTY_TWO")
})

test_that("diff_drafts() names a broken draft block by line, as check_markers() does", {
	skip_if_not_installed("diffobj")
	old <- write_md(c("Intro.", "", "DRAFT_CONTENT_START [placeholder_total]{custom-style=\"PlaceholderMarker\"} 42"))
	new <- write_md("Intro.")
	expect_warning(diff_drafts(old, new, format = "raw"), "line 3: the block for placeholder_total has no DRAFT_CONTENT_END")
})

test_that("check_markers() handles several one-line blocks on the same line", {
	md <- write_md(
		"DRAFT_CONTENT_START [placeholder_a]{custom-style=\"PlaceholderMarker\"} 1 DRAFT_CONTENT_END and DRAFT_CONTENT_START lost marker DRAFT_CONTENT_END"
	)
	out <- suppressMessages(check_markers(md))
	expect_equal(out$issue, "no-placeholder")
	expect_equal(out$line, 1)
})

test_that("check_markers(code_content =) reports chunk placeholders that share a line", {
	md <- write_md(c("See placeholder_plot here.", "", "placeholder_plot", "", "Total placeholder_total"))
	spec <- define_content(placeholder_id = "plot", output_mode = "chunk", content = plot(1))
	map <- placeholder_map(specs = list(spec), scalars = list(total = 1))

	out <- suppressMessages(check_markers(md, code_content = map))
	expect_equal(out$line, 1)
	expect_equal(out$issue, "chunk-not-alone")
	expect_equal(nrow(suppressMessages(check_markers(md))), 0)
})
