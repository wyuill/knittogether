# The workflow's central claim: content written from R survives a trip through Word and back, and is refreshed (not
# duplicated) when the R code changes. Needs Pandoc to stand in for Word.

test_that("draft content survives a Word round trip and is refreshed, not duplicated", {
	skip_if_no_pandoc()
	tmp <- withr::local_tempdir()

	# 1. A Word draft with a placeholder, as the writer would have it
	draft_md <- file.path(tmp, "draft.md")
	writeLines(c("# Report", "", "In total, placeholder_total people were referred."), draft_md)
	draft_docx <- file.path(tmp, "draft.docx")
	md_to_office(draft_md, draft_docx)

	# 2. The coder converts it, cleans it and fills in R output (draft mode on, as the default)
	md <- file.path(tmp, "work.md")
	convert_markdown(draft_docx, markdown_file = md, media_base_dir = NULL)
	clean_markdown(md, clear_placeholder_styling = TRUE)
	replace_placeholders(md, code_content = list(total = "42"), draft_mode = TRUE)
	filled <- paste(readLines(md, warn = FALSE), collapse = "\n")
	start_fence <- "placeholder_start_total"
	expect_match(filled, start_fence, fixed = TRUE)
	expect_match(filled, "42", fixed = TRUE)

	# 3. The writer edits the filled draft in Word (modelled by pandoc round trip) and it comes back to the coder
	edited_docx <- file.path(tmp, "edited.docx")
	md_to_office(md, edited_docx)
	md2 <- file.path(tmp, "back.md")
	convert_markdown(edited_docx, markdown_file = md2, media_base_dir = NULL)
	clean_markdown(md2, clear_draft = TRUE, clear_placeholder_styling = TRUE)
	cleared <- readLines(md2, warn = FALSE)
	expect_false(any(grepl("placeholder_(start|end)_", cleared)))
	expect_false(any(grepl("42", cleared, fixed = TRUE)))
	expect_equal(sum(grepl("placeholder_total", cleared, fixed = TRUE)), 1L)

	# 4. The R result changes; re-running replaces the old output rather than adding a second copy
	replace_placeholders(md2, code_content = list(total = "43"), draft_mode = TRUE)
	refreshed <- readLines(md2, warn = FALSE)
	expect_equal(sum(grepl("43", refreshed, fixed = TRUE)), 1L)
	expect_false(any(grepl("42", refreshed, fixed = TRUE)))
	expect_equal(sum(grepl(start_fence, refreshed, fixed = TRUE)), 1L)
})

# Rounds and the validation report, end to end. Pandoc stands in for Word and for Quarto: it writes the writer's
# draft, the "rendered" document (from the filled Markdown) and the writer's edited version (from Markdown edited
# here). The plot is a committed PNG, so its bytes are the same each time.

# Absolute paths, found now: the tests below change into a temp folder
fixture_paths <- c(
	plot_a.png = normalizePath(testthat::test_path("fixtures", "plot_a.png")),
	plot_b.png = normalizePath(testthat::test_path("fixtures", "plot_b.png"))
)
fixture_png <- function(name) fixture_paths[[name]]

# Round 1 of a report with three totals and a plot: returns the folder it runs in
start_report <- function() {
	skip_if_no_pandoc()
	tmp <- withr::local_tempdir(.local_envir = parent.frame())
	withr::local_dir(tmp, .local_envir = parent.frame())
	file.copy(fixture_png("plot_a.png"), "plot.png")
	writeLines(
		c(
			"# Results",
			"",
			"In total placeholder_total people. Again placeholder_total. And placeholder_total at the end.",
			"",
			"## Plot",
			"",
			"placeholder_plot",
			"",
			"Text after the plot."
		),
		"draft.md"
	)
	md_to_office("draft.md", "draft.docx")
	tmp
}
report_content <- placeholder_map(scalars = list(total = 42, plot = "![A square](plot.png)"))

run_round <- function(input, name, ...) {
	suppressMessages(run_workflow(
		input_file = input,
		markdown_file = "report.md",
		media_base_dir = ".",
		clear_draft = TRUE,
		fence_style = "none",
		code_content = report_content,
		round_name = name,
		...
	))
	file.path("_rounds", name)
}

test_that("a round with no edits by the writer is ok everywhere", {
	start_report()
	r1 <- run_round("draft.docx", "report_20261217_100000")
	md_to_office("report.md", file.path(r1, "05_rendered.docx"))

	# The writer sends the rendered document back unchanged
	r2 <- run_round(file.path(r1, "05_rendered.docx"), "report_20261217_110000")
	md_to_office("report.md", file.path(r2, "05_rendered.docx"))
	report <- suppressMessages(validation_report(report_content, round_dir = r2, html_file = NULL))

	expect_identical(report$placeholder, c("total #1", "total #2", "total #3", "plot"))
	expect_true(all(report$overall == "ok"), label = paste(report$notes, collapse = " | "))
	expect_identical(report$value, c("42", "42", "42", "[image] A square"))
	expect_identical(report$location, c("Results", "Results", "Results", "Results › Plot"))
})

test_that("the report finds a deleted placeholder, a moved plot and a replaced image", {
	start_report()
	r1 <- run_round("draft.docx", "report_20261217_100000")
	md_to_office("report.md", file.path(r1, "05_rendered.docx"))

	# The writer's edits: delete the second total, move the plot below the text, and replace its picture
	convert_markdown(file.path(r1, "05_rendered.docx"), markdown_file = "edit.md", media_base_dir = "edit")
	txt <- paste(readLines("edit.md"), collapse = "\n")
	txt <- sub("Again\\s+placeholder_start_total\\s+42\\s+placeholder_end_total\\.\\s", "", txt)
	plot_block <- regmatches(
		txt,
		regexpr("(?s)placeholder_start_plot.*?placeholder_end_plot", txt, perl = TRUE)
	)
	txt <- sub(plot_block, "", txt, fixed = TRUE)
	txt <- sub("Text after the plot.", paste0("Text after the plot.\n\n", plot_block), txt, fixed = TRUE)
	writeLines(txt, "edit.md")
	image <- list.files(file.path("edit", "media"), full.names = TRUE)
	expect_length(image, 1L)
	file.copy(fixture_png("plot_b.png"), image, overwrite = TRUE)
	md_to_office("edit.md", "returned.docx")

	r2 <- run_round("returned.docx", "report_20261217_110000", report = "none")
	report <- suppressMessages(validation_report(report_content, round_dir = r2, html_file = NULL))

	status <- stats::setNames(report$returned_status, report$placeholder)
	expect_identical(status[["total #1"]], "ok")
	expect_identical(status[["total #2"]], "problem")
	expect_identical(status[["total #3"]], "ok")
	expect_identical(status[["plot"]], "warn")
	expect_match(report$notes[report$placeholder == "total #2"], "missing: it was between", fixed = TRUE)
	plot_notes <- report$notes[report$placeholder == "plot"]
	expect_match(plot_notes, "moved", fixed = TRUE)
	expect_match(plot_notes, "output changed in Word", fixed = TRUE)
})

test_that("a deleted end fence stops the next round before anything is lost", {
	start_report()
	r1 <- run_round("draft.docx", "report_20261217_100000")
	md_to_office("report.md", file.path(r1, "05_rendered.docx"))

	convert_markdown(file.path(r1, "05_rendered.docx"), markdown_file = "edit.md", media_base_dir = "edit")
	# The end fence of the first total goes, so its block runs on into the next one
	txt <- sub("(placeholder_start_total\\s+42)\\s+placeholder_end_total", "\\1", paste(readLines("edit.md"), collapse = "\n"))
	writeLines(txt, "edit.md")
	md_to_office("edit.md", "returned.docx")

	expect_error(
		run_round("returned.docx", "report_20261217_110000"),
		"another start fence inside the block for placeholder_total",
		class = "knittogether_error"
	)
	# clean_markdown() stopped after the conversion: the round keeps the writer's file and its Markdown, and nothing
	# was cleared or filled
	r2 <- file.path("_rounds", "report_20261217_110000")
	expect_setequal(list.files(r2), c("01_returned.docx", "02_converted.md", "media"))
})

test_that("a PowerPoint round is checked the same way", {
	skip_if_pandoc_too_old()
	tmp <- withr::local_tempdir()
	withr::local_dir(tmp)
	md_to_office(
		c("## First slide", "", "The total was placeholder_total.", "", "## Second slide", "", "Mean placeholder_mean."),
		"draft.pptx"
	)
	content <- placeholder_map(scalars = list(total = 42, mean = 3.5))

	suppressMessages(run_workflow(
		input_file = "draft.pptx",
		markdown_file = "slides.md",
		media_base_dir = ".",
		code_content = content,
		round_name = "slides_20261217_100000"
	))
	r1 <- file.path("_rounds", "slides_20261217_100000")
	md_to_office("slides.md", file.path(r1, "05_rendered.pptx"))

	report <- suppressMessages(validation_report(content, round_dir = r1, html_file = NULL))
	expect_identical(report$id, c("total", "mean"))
	expect_true(all(report$overall == "ok"), label = paste(report$notes, collapse = " | "))
	expect_identical(report$location, c("First slide", "Second slide"))
	expect_identical(report$value, c("42", "3.5"))
})

test_that("a round with the bundled example document checks every placeholder in it", {
	pandoc_bin()
	tmp <- withr::local_tempdir()
	withr::local_dir(tmp)
	example <- system.file("extdata", "placeholder_styling_example.docx", package = "knittogether")
	ids <- c("bold", "bracketed", "highlight", "mtcarsplot", "nmtcars", "styled", "super", "total")
	content <- do.call(placeholder_map, list(scalars = stats::setNames(as.list(seq_along(ids)), ids)))

	suppressMessages(run_workflow(
		input_file = example,
		markdown_file = "example.md",
		media_base_dir = ".",
		code_content = content,
		round_name = "example_20261217_100000"
	))
	report <- utils::read.csv(file.path("_rounds", "example_20261217_100000", "report.csv"), stringsAsFactors = FALSE)
	expect_setequal(unique(report$id), ids)
	expect_true(all(report$status[report$stage %in% c("code", "returned", "cleaned", "filled")] == "ok"))
})

# The whole workflow as it's used: inline R in a heading and a table cell, asis text, a plot and a table from chunks,
# filled into a .qmd and rendered to Word by Quarto. The rendered document goes back to the writer for two rounds:
# one unchanged, one with edits and changed code. Slow, so skipped on CRAN.
test_that("three rounds with real R output, rendered by Quarto, are filled and checked correctly", {
	skip_on_cran()
	skip_if_not_installed("quarto")
	skip_if(is.null(.quarto_bin()), "Quarto not installed")
	.local_quarto_path()
	skip_if_no_pandoc()
	tmp <- withr::local_tempdir()
	withr::local_dir(tmp)

	writeLines(
		c(
			"# Cars: placeholder_ncars",
			"",
			"The mean is placeholder_mean miles per gallon.",
			"",
			"| Measure | Value |",
			"|---|---|",
			"| Cars | placeholder_ncars |",
			"| Note | placeholder_note |",
			"",
			"placeholder_plot",
			"",
			"placeholder_table",
			"",
			"The end."
		),
		"draft.md"
	)
	md_to_office("draft.md", "draft.docx")
	writeLines(c("---", "format: docx", "---", "", "{{< include report.qmd >}}"), "doc.qmd")
	content <- function(digits) {
		placeholder_map(
			specs = list(
				define_content("ncars", "inline", nrow(mtcars)),
				define_content("mean", "inline", round(mean(mtcars$mpg), !!digits)),
				define_content("note", "asis", "**bold note**"),
				define_content(
					"plot",
					"chunk",
					plot(mtcars$wt, mtcars$mpg),
					chunk_options = list(echo = FALSE, fig.cap = "Weight")
				),
				define_content("table", "chunk", knitr::kable(head(mtcars[, 1:3], 3)), chunk_options = list(echo = FALSE))
			)
		)
	}
	round <- function(input, name, digits = 1) {
		suppressMessages(run_workflow(
			input_file = input,
			markdown_file = "report.md",
			markdown_output_ext = "qmd",
			fence_style = "none",
			code_content = content(digits),
			round_name = name,
			render = "doc.qmd"
		))
		csv <- utils::read.csv(file.path("_rounds", name, "report.csv"), stringsAsFactors = FALSE)
		csv[csv$time == max(csv$time), ]
	}
	not_ok <- function(report) {
		bad <- report[report$status != "ok", ]
		stats::setNames(bad$status, paste(bad$placeholder, bad$stage))
	}

	# Round 1: every placeholder is filled, and the inline values in the heading and table cells stay on their line
	r1 <- round("draft.docx", "r1")
	expect_length(not_ok(r1), 0L)
	expect_setequal(
		list.files(file.path("_rounds", "r1")),
		c(
			"01_returned.docx",
			"02_converted.md",
			"03_cleaned.md",
			"04_filled.qmd",
			"05_rendered.docx",
			"05_rendered.md",
			"05_rendered_media",
			"report.csv"
		)
	)
	filled <- readLines("report.qmd")
	expect_match(filled[1], "^# Cars: placeholder_start_ncars .* placeholder_end_ncars$")
	expect_true(any(grepl("Note .*placeholder_start_note \\*\\*bold note\\*\\* placeholder_end_note", filled)))
	code_rows <- r1[r1$stage == "code", ]
	expect_identical(code_rows$placeholder, c("ncars #1", "ncars #2", "mean", "note", "plot", "table"))
	# The rendered output of each, as the report shows it: R ran, the plot is shown by its caption, and the table by its
	# cells without its rules
	expect_identical(code_rows$value[1:5], c("32", "32", "20.1", "**bold note**", "[image] Weight"))
	expect_match(code_rows$value[6], "^mpg cyl disp Mazda RX4 21.0 6 160")

	# Round 2: the writer sends the rendered document back unchanged, and everything is still ok
	r2 <- round(file.path("_rounds", "r1", "05_rendered.docx"), "r2")
	expect_length(not_ok(r2), 0L)

	# Round 3: the writer rewords a sentence and deletes the table row holding the note, and the code for the mean
	# changes. Only those are reported, and nothing is filled twice.
	convert_markdown(file.path("_rounds", "r2", "05_rendered.docx"), markdown_file = "edit.md", media_base_dir = "edit")
	txt <- paste(readLines("edit.md"), collapse = "\n")
	txt <- sub("The mean is", "On average, the fuel economy is", txt, fixed = TRUE)
	txt <- sub("(?s)\\n  Note .*?placeholder_end_note\\n", "\n", txt, perl = TRUE)
	writeLines(txt, "edit.md")
	md_to_office("edit.md", "back.docx", args = "--resource-path=edit")
	r3 <- round("back.docx", "r3", digits = 2)
	expect_identical(
		not_ok(r3),
		c(
			"mean code" = "warn",
			"mean rendered" = "warn",
			"note returned" = "problem",
			"note cleaned" = "not_run",
			"note filled" = "not_run",
			"note rendered" = "not_run"
		)
	)
	expect_match(r3$notes[r3$id == "note"][1], "missing: it was between \"Note\"", fixed = TRUE)
	filled <- readLines("report.qmd")
	expect_identical(sum(grepl("placeholder_start_", filled)), 5L)
	expect_identical(sum(grepl("placeholder_end_", filled)), 5L)
	expect_true(any(grepl("^On average, the fuel economy is placeholder_start_mean", filled)))
})

test_that("fences for an ID with several underscores survive a trip through Word, inline and on their own lines", {
	skip_if_no_pandoc()
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "work.md")
	writeLines(c("Mean placeholder_mean_mpg_2024 here.", "", "placeholder_tab_by_cyl"), md)
	map <- placeholder_map(
		specs = list(define_content("tab_by_cyl", "asis", "Some **asis** text")),
		scalars = list(mean_mpg_2024 = 20.1)
	)
	replace_placeholders(md, code_content = map)
	back <- file.path(tmp, "back.md")
	convert_markdown(md_to_office(md, file.path(tmp, "sent.docx")), markdown_file = back, media_base_dir = NULL)
	expect_identical(suppressMessages(check_drafts(back))$issue, character())
	# Pandoc may wrap the sentence differently, so it's compared as one string
	expect_identical(
		paste(clean_markdown(back, clear_draft = TRUE), collapse = " "),
		"Mean placeholder_mean_mpg_2024 here.  placeholder_tab_by_cyl"
	)
})
