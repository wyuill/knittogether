# The status rules of the validation report, tested on hand-written stages: no files, no Pandoc.

marker <- function(id) sprintf("[placeholder_%s]{custom-style=\"PlaceholderMarker\"}", id)
block <- function(id, output) paste("DRAFT_CONTENT_START", marker(id), output, "DRAFT_CONTENT_END")
stage <- function(...) .parse_stage(c(...))

# A document with a sentence either side of one placeholder, as each stage of a round has it
doc <- function(middle) c("# Results", "", paste("The total was", middle, "people this year."), "", "The end.")
previous <- stage(doc(block("total", "42")))
returned <- previous
cleaned <- stage(doc("placeholder_total"))
filled <- stage(doc(block("total", "`r n`")))
rendered <- stage(doc(block("total", "42")))

code <- .code_table(placeholder_map(scalars = list(total = 42)))

# The report for the stages above, with any of them replaced (or set to NULL) through `...`
build <- function(..., code_table = code, previous_kind = "rendered") {
	stages <- list(previous = previous, returned = returned, cleaned = cleaned, filled = filled, rendered = rendered)
	given <- list(...)
	stages[names(given)] <- given
	.build_report(stages, code_table, previous_kind)
}
statuses <- function(report, row = 1L) {
	unlist(
		report[row, c("code_status", "returned_status", "cleaned_status", "filled_status", "rendered_status")],
		use.names = FALSE
	)
}

test_that("a placeholder that went through every stage as expected is ok everywhere", {
	report <- build()
	expect_identical(nrow(report), 1L)
	expect_identical(statuses(report), rep("ok", 5))
	expect_identical(report$overall, "ok")
	expect_identical(report$value, "42")
	expect_identical(report$location, "Results")
	expect_identical(report$context_before, "Results The total was")
	expect_true(is.na(report$context_now))
	expect_identical(report$notes, "")
})

test_that("each scenario gets the status and note it should", {
	cases <- list(
		list(
			name = "marker deleted",
			args = list(returned = stage(doc("DRAFT_CONTENT_START 42 DRAFT_CONTENT_END"))),
			stage = "returned",
			status = "problem",
			note = "missing: it was between"
		),
		list(
			name = "END deleted",
			args = list(returned = stage(doc(paste("DRAFT_CONTENT_START", marker("total"), "42")))),
			stage = "returned",
			status = "problem",
			note = "broken draft block: start-without-end"
		),
		list(
			name = "moved",
			args = list(
				returned = stage(c(
					"# Results",
					"",
					"The total was people this year.",
					"",
					paste("The end.", block("total", "42"))
				))
			),
			stage = "returned",
			status = "warn",
			note = "moved: the text on both sides of it changed"
		),
		list(
			name = "deletion pending in tracked changes",
			args = list(returned = stage(doc(paste0("{--", block("total", "42"), "--}")))),
			stage = "returned",
			status = "warn",
			note = "a tracked change deletes it"
		),
		list(
			name = "marker not first in its block",
			args = list(returned = stage(doc(paste("DRAFT_CONTENT_START 42", marker("total"), "DRAFT_CONTENT_END")))),
			stage = "returned",
			status = "warn",
			note = "the marker isn't at the start of its block"
		),
		list(
			name = "output replaced in Word",
			args = list(returned = stage(doc(block("total", "43")))),
			stage = "returned",
			status = "warn",
			note = "output changed in Word"
		),
		list(
			name = "not cleared",
			args = list(cleaned = stage(doc(block("total", "42")))),
			stage = "cleaned",
			status = "problem",
			note = "still in a draft block: not cleared"
		),
		list(
			name = "lost when clearing",
			args = list(cleaned = stage(doc("nothing"))),
			stage = "cleaned",
			status = "problem",
			note = "lost when clearing the draft"
		),
		list(
			name = "not filled",
			args = list(filled = stage(c(doc("placeholder_total"), "", block("other", "1")))),
			stage = "filled",
			status = "problem",
			note = "not filled"
		),
		list(
			name = "broken block after filling",
			args = list(filled = stage(doc(paste("DRAFT_CONTENT_START", marker("total"), "`r n`")))),
			stage = "filled",
			status = "problem",
			note = "broken draft block: start-without-end"
		),
		list(
			name = "no marker after filling",
			args = list(filled = stage(c(doc("nothing"), "", block("other", "1")))),
			stage = "filled",
			status = "warn",
			note = "no marker after filling"
		),
		list(
			name = "empty output",
			args = list(rendered = stage(doc(block("total", "")))),
			stage = "rendered",
			status = "problem",
			note = "the output is empty"
		),
		list(
			name = "R error in the output",
			args = list(rendered = stage(doc(block("total", "Error in eval(expr): object 'n' not found")))),
			stage = "rendered",
			status = "problem",
			note = "the output contains an R error"
		),
		list(
			name = "output changed since the last round",
			args = list(rendered = stage(doc(block("total", "43")))),
			stage = "rendered",
			status = "warn",
			note = "output changed since the last round"
		),
		list(name = "stage not given", args = list(rendered = NULL), stage = "rendered", status = "not_run", note = NULL)
	)
	for (case in cases) {
		report <- do.call(build, case$args)
		row <- which(report$id == "total")[1]
		# Only the stage the scenario is about changes: the others are still ok
		expected <- setNames(rep("ok", 5), c("code", "returned", "cleaned", "filled", "rendered"))
		expected[case$stage] <- case$status
		expect_identical(statuses(report, row), unname(expected), label = case$name)
		if (!is.null(case$note)) {
			expect_match(report$notes[row], case$note, fixed = TRUE, label = case$name)
		}
	}
})

test_that("a deleted marker also shows its orphan block", {
	report <- build(returned = stage(doc("DRAFT_CONTENT_START 42 DRAFT_CONTENT_END")))
	orphan <- report[is.na(report$id), ]
	expect_identical(nrow(orphan), 1L)
	expect_match(orphan$placeholder, "draft block with no placeholder", fixed = TRUE)
	expect_identical(orphan$returned_status, "problem")
	expect_identical(orphan$value, "42")
})

test_that("a copied block is reported as an extra copy", {
	report <- build(
		returned = stage(c(doc(block("total", "42")), "", paste("Copied here", block("total", "42"), "too.")))
	)
	expect_identical(report$placeholder, c("total #1", "total #2"))
	expect_identical(report$returned_status, c("ok", "warn"))
	expect_match(report$notes[2], "an extra copy of this placeholder", fixed = TRUE)
})

test_that("a new placeholder typed by the writer is noted", {
	code2 <- .code_table(placeholder_map(scalars = list(total = 42, extra = 1)))
	report <- build(returned = stage(c(doc(block("total", "42")), "", "New placeholder_extra here.")), code_table = code2)
	extra <- report[report$id == "extra", ]
	expect_identical(extra$returned_status, "warn")
	expect_match(extra$notes, "new placeholder", fixed = TRUE)
})

test_that("a placeholder with no content, and content with no placeholder, are problems", {
	code2 <- .code_table(placeholder_map(scalars = list(total = 42, unused = 1)))
	report <- build(
		returned = stage(c(doc(block("total", "42")), "", "Unknown placeholder_mystery.")),
		code_table = code2
	)
	mystery <- report[report$id %in% "mystery", ]
	expect_identical(mystery$code_status, "problem")
	expect_match(mystery$notes, "no content defined", fixed = TRUE)
	unused <- report[report$id %in% "unused", ]
	expect_identical(unused$returned_status, "problem")
	expect_match(unused$notes, "content defined but the placeholder isn't in the document", fixed = TRUE)
})

test_that("changed code is flagged against the latest run in the last report", {
	csv <- withr::local_tempfile(fileext = ".csv")
	# A report CSV with one row per run, named by its time
	code_after <- function(...) {
		runs <- c(...)
		utils::write.csv(
			data.frame(time = names(runs), id = "total", stage = "code", code_hash = runs),
			csv,
			row.names = FALSE
		)
		.code_table(placeholder_map(scalars = list(total = 42)), previous_reports = csv)
	}
	old <- rlang::hash("41")
	expect_identical(build(code_table = code_after("1" = code$code_hash, "2" = old))$code_status, "warn")
	expect_identical(build(code_table = code_after("1" = old, "2" = code$code_hash))$code_status, "ok")
	# Times are compared as times: 01:10 GMT is later than 01:30 BST, though it sorts first as text
	later <- c("2026-10-25T01:30:00.000+0100" = old, "2026-10-25T01:10:00.000+0000" = code$code_hash)
	expect_identical(build(code_table = code_after(later))$code_status, "ok")
})

test_that("two outputs swapped in Word are flagged as swapped", {
	two <- function(a, b) {
		stage(c("# Results", "", paste("First", block("a", a), "here."), "", paste("Second", block("b", b), "there.")))
	}
	code2 <- .code_table(placeholder_map(scalars = list(a = 1, b = 2)))
	report <- build(
		previous = two("11", "22"),
		returned = two("22", "11"),
		cleaned = NULL,
		filled = NULL,
		rendered = NULL,
		code_table = code2
	)
	expect_identical(report$returned_status, c("warn", "warn"))
	expect_match(report$notes[1], "output now matches what b showed: swapped?", fixed = TRUE)
	expect_match(report$notes[2], "output now matches what a showed: swapped?", fixed = TRUE)
})

test_that("when the middle of three occurrences is deleted, the middle row is the one reported missing", {
	three <- function(...) {
		blocks <- vapply(list(...), function(x) if (is.null(x)) "" else block("total", x), character(1))
		stage(c(
			paste("In total", blocks[1], "people."),
			paste("Again", blocks[2], "today."),
			paste("And", blocks[3], "at the end.")
		))
	}
	prev <- three("42", "42", "42")
	ret <- stage(c(paste("In total", block("total", "42"), "people."), "And", paste(block("total", "42"), "at the end.")))
	report <- build(previous = prev, returned = ret, cleaned = NULL, filled = NULL, rendered = NULL)
	expect_identical(report$returned_status, c("ok", "problem", "ok"))
	expect_match(report$notes[2], "people. Again\" and \"today. And", fixed = TRUE)
})

test_that("a changed output is only ever a warning", {
	report <- build(returned = stage(doc(block("total", "99"))), rendered = stage(doc(block("total", "100"))))
	expect_identical(report$returned_status, "warn")
	expect_identical(report$rendered_status, "warn")
	expect_identical(report$output_changed, TRUE)
})

test_that("in round 1, with no previous round, a placeholder found in the writer's file is ok", {
	report <- build(previous = NULL, returned = stage(doc("placeholder_total")), previous_kind = NULL)
	expect_identical(statuses(report), rep("ok", 5))
	expect_true(is.na(report$output_changed))
})

test_that("outputs aren't compared with a previous round that has only filled Markdown", {
	report <- build(previous = filled, returned = stage(doc(block("total", "43"))), previous_kind = "filled")
	expect_identical(report$returned_status, "ok")
	expect_identical(report$rendered_status, "ok")
})

test_that("a filled stage with no markers at all can't be checked", {
	report <- build(filled = stage(doc("42")))
	expect_identical(report$filled_status, "not_run")
	expect_match(report$notes, "no markers to check", fixed = TRUE)
})
