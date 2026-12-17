# The workflow's central claim: content written from R survives a trip through Word and back, and is refreshed (not
# duplicated) when the R code changes. Needs Pandoc to stand in for Word.

to_docx <- function(md, docx, bin) {
	status <- system2(bin, c(shQuote(md), "-o", shQuote(docx)))
	if (!identical(status, 0L)) {
		stop("pandoc failed to write ", docx, call. = FALSE)
	}
	invisible(docx)
}

test_that("draft content survives a Word round trip and is refreshed, not duplicated", {
	bin <- pandoc_bin()
	tmp <- withr::local_tempdir()

	# 1. A Word draft with a placeholder, as the writer would have it
	draft_md <- file.path(tmp, "draft.md")
	writeLines(c("# Report", "", "In total, placeholder_total people were referred."), draft_md)
	draft_docx <- file.path(tmp, "draft.docx")
	to_docx(draft_md, draft_docx, bin)

	# 2. The coder converts it, cleans it and fills in R output (draft mode on, as the default)
	md <- file.path(tmp, "work.md")
	convert_markdown(draft_docx, markdown_file = md, media_base_dir = NULL)
	clean_markdown(md, clear_placeholder_styling = TRUE)
	replace_placeholders(md, code_content = list(total = "42"), draft_mode = TRUE, marker_mode = "hidden")
	filled <- paste(readLines(md, warn = FALSE), collapse = "\n")
	start_marker <- eval(formals(replace_placeholders)$draft_mode_prefix)
	expect_match(filled, start_marker, fixed = TRUE)
	expect_match(filled, "42", fixed = TRUE)

	# 3. The writer edits the filled draft in Word (modelled by pandoc round trip) and it comes back to the coder
	edited_docx <- file.path(tmp, "edited.docx")
	to_docx(md, edited_docx, bin)
	md2 <- file.path(tmp, "back.md")
	convert_markdown(edited_docx, markdown_file = md2, media_base_dir = NULL)
	clean_markdown(md2, clear_draft = TRUE, clear_placeholder_styling = TRUE)
	cleared <- readLines(md2, warn = FALSE)
	expect_false(any(grepl("DRAFT_CONTENT", cleared, fixed = TRUE)))
	expect_false(any(grepl("42", cleared, fixed = TRUE)))
	expect_equal(sum(grepl("placeholder_total", cleared, fixed = TRUE)), 1L)

	# 4. The R result changes; re-running replaces the old output rather than adding a second copy
	replace_placeholders(md2, code_content = list(total = "43"), draft_mode = TRUE, marker_mode = "hidden")
	refreshed <- readLines(md2, warn = FALSE)
	expect_equal(sum(grepl("43", refreshed, fixed = TRUE)), 1L)
	expect_false(any(grepl("42", refreshed, fixed = TRUE)))
	expect_equal(sum(grepl(start_marker, refreshed, fixed = TRUE)), 1L)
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
start_report <- function(bin) {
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
	to_docx("draft.md", "draft.docx", bin)
	tmp
}
report_content <- placeholder_map(scalars = list(total = 42, plot = "![A square](plot.png)"))

run_round <- function(input, name, ...) {
	suppressMessages(run_workflow(
		input_file = input,
		markdown_file = "report.md",
		media_base_dir = ".",
		clear_draft = TRUE,
		code_content = report_content,
		round_name = name,
		...
	))
	file.path("_rounds", name)
}

test_that("a round with no edits by the writer is ok everywhere", {
	bin <- pandoc_bin()
	start_report(bin)
	r1 <- run_round("draft.docx", "report_20261217_100000")
	to_docx("report.md", file.path(r1, "05_rendered.docx"), bin)

	# The writer sends the rendered document back unchanged
	r2 <- run_round(file.path(r1, "05_rendered.docx"), "report_20261217_110000")
	to_docx("report.md", file.path(r2, "05_rendered.docx"), bin)
	report <- suppressMessages(validation_report(report_content, round_dir = r2, html_file = NULL))

	expect_identical(report$placeholder, c("total #1", "total #2", "total #3", "plot"))
	expect_true(all(report$overall == "ok"), label = paste(report$notes, collapse = " | "))
	expect_identical(report$value, c("42", "42", "42", "[image] A square"))
	expect_identical(report$location, c("Results", "Results", "Results", "Results › Plot"))
})

test_that("the report finds a deleted placeholder, a moved plot and a replaced image", {
	bin <- pandoc_bin()
	start_report(bin)
	r1 <- run_round("draft.docx", "report_20261217_100000")
	to_docx("report.md", file.path(r1, "05_rendered.docx"), bin)

	# The writer's edits: delete the second total, move the plot below the text, and replace its picture
	convert_markdown(file.path(r1, "05_rendered.docx"), markdown_file = "edit.md", media_base_dir = "edit")
	txt <- paste(readLines("edit.md"), collapse = "\n")
	txt <- sub("Again DRAFT_CONTENT_START placeholder_total 42\nDRAFT_CONTENT_END\\. ", "", txt)
	plot_block <- regmatches(
		txt,
		regexpr("(?s)DRAFT_CONTENT_START placeholder_plot.*?DRAFT_CONTENT_END", txt, perl = TRUE)
	)
	txt <- sub(plot_block, "", txt, fixed = TRUE)
	txt <- sub("Text after the plot.", paste0("Text after the plot.\n\n", plot_block), txt, fixed = TRUE)
	writeLines(txt, "edit.md")
	image <- list.files(file.path("edit", "media"), full.names = TRUE)
	expect_length(image, 1L)
	file.copy(fixture_png("plot_b.png"), image, overwrite = TRUE)
	to_docx("edit.md", "returned.docx", bin)

	r2 <- run_round("returned.docx", "report_20261217_110000", report = "none")
	report <- suppressMessages(validation_report(report_content, round_dir = r2, html_file = NULL))

	status <- stats::setNames(report$returned_status, report$placeholder)
	expect_identical(status[["total #1"]], "ok")
	expect_identical(status[["total #2"]], "problem")
	expect_identical(status[["total #3"]], "ok")
	expect_identical(status[["plot"]], "warn")
	expect_match(report$notes[report$placeholder == "total #2"], "missing: it was between", fixed = TRUE)
	plot_notes <- report$notes[report$placeholder == "plot"]
	print(report[report$placeholder == "plot", c("returned_status", "notes", "fingerprint")])
	print(list.files(r2, recursive = TRUE))
	print(tools::md5sum(list.files(c(r1, r2, "edit"), pattern = "png$", recursive = TRUE, full.names = TRUE)))
	print(grep("png", readLines(file.path(r2, "03_cleaned.md")), value = TRUE))
	print(list.files(r1, recursive = TRUE))
	expect_match(plot_notes, "moved", fixed = TRUE)
	expect_match(plot_notes, "output changed in Word", fixed = TRUE)
})

test_that("a deleted marker stops the next round before anything is lost", {
	bin <- pandoc_bin()
	start_report(bin)
	r1 <- run_round("draft.docx", "report_20261217_100000")
	to_docx("report.md", file.path(r1, "05_rendered.docx"), bin)

	convert_markdown(file.path(r1, "05_rendered.docx"), markdown_file = "edit.md", media_base_dir = "edit")
	txt <- sub(
		"DRAFT_CONTENT_START placeholder_total 42",
		"DRAFT_CONTENT_START 42",
		paste(readLines("edit.md"), collapse = "\n"),
		fixed = TRUE
	)
	writeLines(txt, "edit.md")
	to_docx("edit.md", "returned.docx", bin)

	expect_error(
		run_round("returned.docx", "report_20261217_110000"),
		"a draft block with no placeholder",
		class = "knittogether_error"
	)
	# clean_markdown() stopped after the conversion: the round keeps the writer's file and its Markdown, and nothing
	# was cleared or filled
	r2 <- file.path("_rounds", "report_20261217_110000")
	expect_setequal(list.files(r2), c("01_returned.docx", "02_converted.md", "media"))
})

test_that("a PowerPoint round is checked the same way", {
	skip_if_pandoc_too_old()
	bin <- pandoc_bin()
	tmp <- withr::local_tempdir()
	withr::local_dir(tmp)
	writeLines(
		c("## First slide", "", "The total was placeholder_total.", "", "## Second slide", "", "Mean placeholder_mean."),
		"draft.md"
	)
	status <- system2(bin, c("draft.md", "-o", "draft.pptx"))
	expect_identical(status, 0L)
	content <- placeholder_map(scalars = list(total = 42, mean = 3.5))

	suppressMessages(run_workflow(
		input_file = "draft.pptx",
		markdown_file = "slides.md",
		media_base_dir = ".",
		code_content = content,
		round_name = "slides_20261217_100000"
	))
	r1 <- file.path("_rounds", "slides_20261217_100000")
	expect_identical(system2(bin, c("slides.md", "-o", shQuote(file.path(r1, "05_rendered.pptx")))), 0L)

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
	example <- system.file("extdata", "PlaceholderMarker_example.docx", package = "knittogether")
	ids <- c("invisible", "mtcarsplot", "nmtcars", "visible")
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
	bin <- pandoc_bin()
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
	to_docx("draft.md", "draft.docx", bin)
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
			output_file_ext = "qmd",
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
	expect_match(filled[1], "^# Cars: DRAFT_CONTENT_START .* DRAFT_CONTENT_END$")
	expect_true(any(grepl("Note .*DRAFT_CONTENT_START .*\\*\\*bold note\\*\\* DRAFT_CONTENT_END$", filled)))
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
	txt <- sub("(?s)\\n  Note .*?DRAFT_CONTENT_END\\n", "\n", txt, perl = TRUE)
	writeLines(txt, "edit.md")
	expect_identical(system2(bin, c("edit.md", "--resource-path=edit", "-o", "back.docx")), 0L)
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
	expect_identical(sum(grepl("DRAFT_CONTENT_START", filled)), 5L)
	expect_identical(sum(grepl("DRAFT_CONTENT_END", filled)), 5L)
	expect_true(any(grepl("^On average, the fuel economy is DRAFT_CONTENT_START", filled)))
})
