# validation_report(): reading the stages of a round, and writing the CSV and HTML. The status rules are tested in
# test-status.R. Only one test here writes the HTML report, because it takes about a second.

block <- function(id, output) paste0("placeholder_start_", id, " ", output, " placeholder_end_", id)
doc <- function(middle) c("# Results", "", paste("The total was", middle, "people this year."))

# A round folder with the converted, cleaned and filled stages, and optionally the rendered Markdown
make_round <- function(parent, name, returned = doc(block("total", "42")), rendered = doc(block("total", "42"))) {
	round <- file.path(parent, name)
	dir.create(round, recursive = TRUE)
	writeLines(returned, file.path(round, "02_converted.md"))
	writeLines(doc("placeholder_total"), file.path(round, "03_cleaned.md"))
	writeLines(doc(block("total", "`r n`")), file.path(round, "04_filled.md"))
	if (!is.null(rendered)) {
		writeLines(rendered, file.path(round, "05_rendered.md"))
	}
	round
}
content <- placeholder_map(scalars = list(total = 42))

test_that("the summary counts placeholders, and their uses when one is used more than once", {
	dir <- withr::local_tempdir()
	filled <- file.path(dir, "filled.md")
	writeLines(c(block("total", "1"), "", block("total", "1"), "", block("mean", "2")), filled)
	code <- placeholder_map(scalars = list(total = 1, mean = 2))
	expect_message(validation_report(code, filled = filled, output_dir = NULL), "2 placeholders (3 uses) checked", fixed = TRUE)
})

test_that("the CSV has one row per placeholder and stage, with the expected columns", {
	dir <- withr::local_tempdir()
	round <- make_round(dir, "report_20261217_100000")
	expect_message(
		report <- validation_report(content, round_dir = round, html_file = NULL),
		"1 placeholder checked, no problems"
	)

	csv <- utils::read.csv(file.path(round, "report.csv"), stringsAsFactors = FALSE)
	expect_identical(
		names(csv),
		c(
			"time",
			"placeholder",
			"id",
			"occurrence",
			"stage",
			"status",
			"description",
			"value",
			"location",
			"context_before",
			"context_after",
			"fingerprint",
			"code_hash",
			"notes"
		)
	)
	expect_identical(csv$stage, c("code", "returned", "cleaned", "filled", "rendered"))
	expect_identical(csv$status, rep("ok", 5))
	expect_false(file.exists(file.path(round, "report.html")))
	expect_identical(report$placeholder, "total")
})

test_that("a broken draft block is counted under the placeholder its fence names", {
	dir <- withr::local_tempdir()
	returned <- c(doc(block("total", "42")), "", "A block whose start fence was deleted placeholder_end_other")
	round <- make_round(dir, "report_20261217_100000", returned = returned)
	expect_message(
		report <- validation_report(content, round_dir = round, html_file = NULL),
		"2 placeholders checked: 1 with problems"
	)
	expect_match(report$notes[report$id == "other"], "broken draft block: end-without-start", fixed = TRUE)
})

test_that("each run is added to the CSV, so it keeps a history", {
	dir <- withr::local_tempdir()
	round <- make_round(dir, "report_20261217_100000")
	suppressMessages(validation_report(content, round_dir = round, html_file = NULL))
	Sys.sleep(0.01)
	suppressMessages(validation_report(placeholder_map(scalars = list(total = 43)), round_dir = round, html_file = NULL))

	csv <- utils::read.csv(file.path(round, "report.csv"), stringsAsFactors = FALSE)
	expect_identical(length(unique(csv$time)), 2L)
	expect_identical(nrow(csv), 10L)
	# The second run compares the code with the first
	latest <- csv[csv$time == max(csv$time) & csv$stage == "code", ]
	expect_identical(latest$status, "warn")
})

test_that("an existing CSV with other columns is moved aside", {
	dir <- withr::local_tempdir()
	round <- make_round(dir, "r")
	utils::write.csv(data.frame(bad_col = "x"), file.path(round, "report.csv"), row.names = FALSE)
	expect_warning(suppressMessages(validation_report(content, round_dir = round, html_file = NULL)), "different columns")
	expect_true(file.exists(file.path(round, "report.csv.bak")))
	expect_identical(names(utils::read.csv(file.path(round, "report.csv")))[1], "time")
})

test_that("the previous round is found next to the round, and used to tell what is missing", {
	dir <- withr::local_tempdir()
	make_round(dir, "report_20261217_100000")
	round2 <- make_round(dir, "report_20261217_110000", returned = doc("nothing"), rendered = NULL)
	report <- suppressMessages(validation_report(content, round_dir = round2, html_file = NULL, csv_file = NULL))
	expect_identical(report$returned_status, "problem")
	expect_match(report$notes, "missing: it was between \"Results The total was\"", fixed = TRUE)
	expect_identical(report$rendered_status, "not_run")
})

test_that("the previous round's filled Markdown is used when it has no rendered document", {
	dir <- withr::local_tempdir()
	make_round(dir, "report_20261217_100000", rendered = NULL)
	round2 <- make_round(dir, "report_20261217_110000", returned = doc(block("total", "changed in Word")))
	report <- suppressMessages(validation_report(content, round_dir = round2, html_file = NULL, csv_file = NULL))
	# Placement is still checked, but outputs can't be compared with code
	expect_identical(report$returned_status, "ok")
})

test_that("stage files can be given without a round folder, and nothing is written without output_dir", {
	dir <- withr::local_tempdir()
	cleaned <- file.path(dir, "cleaned.md")
	filled <- file.path(dir, "filled.md")
	writeLines(c(doc("placeholder_total"), "And placeholder_mystery."), cleaned)
	writeLines(c(doc(block("total", "`r n`")), "And placeholder_mystery."), filled)
	report <- suppressMessages(validation_report(content, cleaned = cleaned, filled = filled))
	expect_identical(report$id, c("total", "mystery"))
	expect_identical(report$filled_status, c("ok", "problem"))
	expect_identical(report$returned_status, c("not_run", "not_run"))
	expect_identical(list.files(dir), c("cleaned.md", "filled.md"))
})

test_that("a missing stage file or round folder is an error", {
	expect_error(validation_report(content, filled = "nope.md"), "File not found", class = "knittogether_error")
	expect_error(
		validation_report(content, round_dir = "no_such_round"),
		"Round folder not found",
		class = "knittogether_error"
	)
	expect_error(validation_report(list(1)), "named list", class = "knittogether_error")
})

test_that("the report table is stable", {
	dir <- withr::local_tempdir()
	make_round(dir, "report_20261217_100000")
	round2 <- make_round(
		dir,
		"report_20261217_110000",
		returned = c(doc(block("total", "42")), "", "Unknown placeholder_mystery here."),
		rendered = doc(block("total", "43"))
	)
	report <- suppressMessages(validation_report(
		placeholder_map(scalars = list(total = 42, unused = 1)),
		round_dir = round2,
		csv_file = NULL,
		html_file = NULL
	))
	shown <- report[, c(
		"placeholder",
		"code_status",
		"returned_status",
		"cleaned_status",
		"filled_status",
		"rendered_status",
		"value",
		"location",
		"notes"
	)]
	expect_snapshot(print(shown, right = FALSE))
})

test_that("the HTML report is written as a table", {
	skip_on_cran()
	skip_if_not_installed("reactable")
	skip_if_not_installed("htmlwidgets")
	dir <- withr::local_tempdir()
	round <- make_round(dir, "r")
	suppressMessages(validation_report(content, round_dir = round))

	html <- file.path(round, "report.html")
	expect_true(file.exists(html))
	page <- paste(readLines(html, warn = FALSE), collapse = "\n")
	expect_match(page, "reactable", fixed = TRUE)
	expect_match(page, "Placeholder report", fixed = TRUE)
})

test_that("a rendered .docx in the round folder is converted for the report", {
	skip_if_no_pandoc()
	dir <- withr::local_tempdir()
	round <- make_round(dir, "r", rendered = NULL)
	md <- file.path(dir, "rendered.md")
	writeLines(doc(block("total", "42")), md)
	run_pandoc(c(shQuote(md), "-o", shQuote(file.path(round, "05_rendered.docx"))))

	report <- suppressMessages(validation_report(content, round_dir = round, csv_file = NULL, html_file = NULL))
	expect_true(file.exists(file.path(round, "05_rendered.md")))
	expect_identical(report$rendered_status, "ok")
	expect_identical(report$value, "42")
})

test_that("a rendered .docx that can't be converted is left out of the report, with a warning", {
	skip_if_no_pandoc()
	dir <- withr::local_tempdir()
	round <- make_round(dir, "r", rendered = NULL)
	writeLines("not a Word file", file.path(round, "05_rendered.docx"))
	expect_warning(
		report <- suppressMessages(validation_report(content, round_dir = round, csv_file = NULL, html_file = NULL)),
		"Couldn't convert"
	)
	expect_identical(report$rendered_status, "not_run")
})

test_that("replace_placeholders(validation_path = ) reports what was filled", {
	dir <- withr::local_tempdir()
	md <- file.path(dir, "doc.md")
	writeLines(c("Total: placeholder_total", "", "Unknown: placeholder_mystery"), md)
	map <- placeholder_map(scalars = list(total = 42, unused = 1))

	validation <- file.path(dir, "validation")
	suppressMessages(replace_placeholders(md, code_content = map, validation_path = validation, html_file = NULL))

	csv <- utils::read.csv(file.path(dir, "validation", "report.csv"), stringsAsFactors = FALSE)
	status <- function(id, s) csv$status[csv$id %in% id & csv$stage == s]
	expect_identical(status("total", "filled"), "ok")
	expect_identical(status("mystery", "code"), "problem")
	expect_identical(status("mystery", "filled"), "problem")
	expect_false(file.exists(file.path(dir, "validation", "report.html")))
})

test_that("replace_placeholders() accepts log_file = NULL and html_file = NULL", {
	dir <- withr::local_tempdir()
	md <- file.path(dir, "doc.md")
	writeLines("Total: placeholder_total", md)
	expect_no_error(suppressMessages(replace_placeholders(
		md,
		code_content = placeholder_map(scalars = list(total = 42)),
		validation_path = file.path(dir, "validation"),
		log_file = NULL,
		html_file = NULL
	)))
	expect_false(file.exists(file.path(dir, "validation", "report.csv")))
})

test_that("run_workflow() makes the report in the round folder", {
	dir <- withr::local_tempdir()
	local_mocked_bindings(
		convert_markdown = function(input_file, markdown_file = "markdown_output.md", media_base_dir = ".", ...) {
			writeLines("Total: [placeholder_total]{custom-style=\"PlaceholderMarker\"}", markdown_file)
		},
		.package = "knittogether"
	)
	suppressMessages(run_workflow(
		input_file = file.path(dir, "draft.docx"),
		markdown_file = file.path(dir, "work.md"),
		code_content = content,
		round_name = "r1"
	))
	csv <- utils::read.csv(file.path(dir, "_rounds", "r1", "report.csv"), stringsAsFactors = FALSE)
	expect_identical(csv$status[csv$stage == "filled"], "ok")
	# The tests set the knittogether.report option to "csv", so no HTML is made
	expect_false(file.exists(file.path(dir, "_rounds", "r1", "report.html")))

	suppressMessages(run_workflow(
		input_file = file.path(dir, "draft.docx"),
		markdown_file = file.path(dir, "work.md"),
		code_content = content,
		round_name = "r2",
		report = "none"
	))
	expect_false(file.exists(file.path(dir, "_rounds", "r2", "report.csv")))
})

test_that("a filled file given as previous isn't compared for output", {
	dir <- withr::local_tempdir()
	filled <- file.path(dir, "filled.md")
	returned <- file.path(dir, "returned.md")
	writeLines(doc(block("total", "`r nrow(mtcars)`")), filled)
	writeLines(doc(block("total", "32")), returned)
	report <- suppressMessages(validation_report(
		content,
		returned = returned,
		previous = filled,
		csv_file = NULL,
		html_file = NULL
	))
	expect_identical(report$returned_status, "ok")
})

test_that("an HTML render in the round folder is noted as not checked", {
	dir <- withr::local_tempdir()
	round <- make_round(dir, "report_20261217_100000", rendered = NULL)
	writeLines("<p>html</p>", file.path(round, "05_rendered.html"))
	report <- suppressMessages(validation_report(content, round_dir = round, html_file = NULL))
	expect_identical(report$rendered_status, "not_run")
	expect_match(report$notes, "only a .docx or .pptx render is checked, not 05_rendered.html", fixed = TRUE)
})

test_that("a rendered .docx that can't be converted doesn't get the HTML/PDF note", {
	dir <- withr::local_tempdir()
	round <- make_round(dir, "report_20261217_100000", rendered = NULL)
	writeLines("not a docx", file.path(round, "05_rendered.docx"))
	local_mocked_bindings(convert_markdown = function(...) stop("bad file"))
	report <- suppressMessages(suppressWarnings(validation_report(content, round_dir = round, html_file = NULL)))
	expect_false(grepl("only a .docx or .pptx", report$notes, fixed = TRUE))
})

test_that("a rendered .docx newer than its Markdown is converted again", {
	dir <- withr::local_tempdir()
	writeLines("old", file.path(dir, "05_rendered.md"))
	writeLines("docx", file.path(dir, "05_rendered.docx"))
	Sys.setFileTime(file.path(dir, "05_rendered.md"), Sys.time() - 60)
	local_mocked_bindings(convert_markdown = function(input_file, markdown_file, ...) writeLines("new", markdown_file))
	expect_identical(readLines(.round_file(dir, "rendered")), "new")
	# Now up to date, so it's read as it is
	local_mocked_bindings(convert_markdown = function(...) stop("converted again"))
	expect_identical(readLines(.round_file(dir, "rendered")), "new")
})
