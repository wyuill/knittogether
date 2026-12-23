write_md <- function(lines) {
	md <- withr::local_tempfile(fileext = ".md", .local_envir = parent.frame())
	writeLines(lines, md)
	md
}

test_that("check_drafts() finds nothing wrong with well-formed draft blocks", {
	md <- write_md(c(
		"Total: placeholder_start_total `r 1 + 1` placeholder_end_total",
		"",
		"placeholder_start_plot",
		"```{r plot}",
		"plot(1:10)",
		"```",
		"placeholder_end_plot",
		"",
		"An empty pair: placeholder_start_n placeholder_end_n"
	))
	out <- suppressMessages(check_drafts(md))
	expect_identical(out, data.frame(line = integer(), issue = character(), snippet = character()))
})

test_that("check_drafts() reports each kind of problem with its line", {
	md <- write_md(c(
		"placeholder_end_z", # 1: end without start
		"placeholder_start_a", # 2: ends with another placeholder's end fence
		"text only",
		"placeholder_end_b",
		"placeholder_start_c", # 5: start, then a nested start
		"text",
		"placeholder_start_d", # 7: nested start, reported at the start of its block (5)
		"placeholder_end_c",
		"placeholder_start_e", # 9: start without end
		"text"
	))
	out <- suppressMessages(check_drafts(md))
	expect_equal(out$line, c(1, 2, 5, 9))
	expect_equal(out$issue, c("end-without-start", "mismatched-end", "nested-start", "start-without-end"))
})

test_that("check_drafts() uses the given prefix", {
	md <- write_md(c("knit_start_total 1 knit_end_total", "placeholder_start_x 2", "knit_start_n 3"))
	out <- suppressMessages(check_drafts(md, placeholder_prefix = "knit_"))
	expect_equal(out$line, 3)
	expect_equal(out$issue, "start-without-end")
})

test_that("check_drafts() errors on a missing file", {
	expect_error(check_drafts("no_such_file.md"), class = "knittogether_error")
})

test_that("diff_drafts() ignores draft blocks and shows the writer's changes", {
	skip_if_not_installed("diffobj")
	old <- write_md(c(
		"The total is placeholder_start_total `r 1 + 1` placeholder_end_total",
		"",
		"An unchanged paragraph."
	))
	new <- write_md(c(
		"The grand total is placeholder_start_total VALUE_FORTY_TWO placeholder_end_total",
		"",
		"An unchanged paragraph."
	))

	d <- diff_drafts(old, new, format = "raw")
	expect_s4_class(d, "Diff")
	txt <- paste(as.character(d), collapse = "\n")
	expect_match(txt, "grand total is placeholder_total")
	expect_false(grepl("VALUE_FORTY_TWO", txt, fixed = TRUE))
	expect_false(grepl("placeholder_start", txt, fixed = TRUE))

	# With ignore_draft = FALSE the R output is compared too
	d_all <- diff_drafts(old, new, ignore_draft = FALSE, format = "raw")
	expect_match(paste(as.character(d_all), collapse = "\n"), "VALUE_FORTY_TWO")
})

test_that("diff_drafts() names a broken draft block by line, as check_drafts() does", {
	skip_if_not_installed("diffobj")
	old <- write_md(c("Intro.", "", "placeholder_start_total 42"))
	new <- write_md("Intro.")
	expect_warning(
		diff_drafts(old, new, format = "raw"),
		"line 3: the block for placeholder_total has no placeholder_end_total"
	)
})

test_that("check_drafts() handles several one-line blocks on the same line", {
	md <- write_md(
		"placeholder_start_a 1 placeholder_end_a and placeholder_start_b 2 placeholder_end_c"
	)
	out <- suppressMessages(check_drafts(md))
	expect_equal(out$issue, "mismatched-end")
	expect_equal(out$line, 1)
})

test_that("check_drafts(code_content =) reports chunk placeholders that share a line", {
	md <- write_md(c("See placeholder_plot here.", "", "placeholder_plot", "", "Total placeholder_total"))
	spec <- define_content(placeholder_id = "plot", output_mode = "chunk", content = plot(1))
	map <- placeholder_map(specs = list(spec), scalars = list(total = 1))

	out <- suppressMessages(check_drafts(md, code_content = map))
	expect_equal(out$line, 1)
	expect_equal(out$issue, "chunk-not-alone")
	expect_equal(nrow(suppressMessages(check_drafts(md))), 0)
})

test_that("check_drafts(code_content =) ignores Word styling on a chunk placeholder", {
	md <- write_md(c("**placeholder_plot**", "", "[placeholder_plot]{.mark}", "", "See *placeholder_plot* here."))
	spec <- define_content(placeholder_id = "plot", output_mode = "chunk", content = plot(1))

	out <- suppressMessages(check_drafts(md, code_content = placeholder_map(specs = list(spec))))
	expect_equal(out$line, 5)
	# The snippet is the line as it is in the file
	expect_equal(out$snippet, "See *placeholder_plot* here.")
})
