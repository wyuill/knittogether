touch_at <- function(path, when) {
	writeLines("x", path)
	Sys.setFileTime(path, when)
	path
}

# Stands in for pandoc: writes markdown with a styled placeholder, as a Word file would give
fake_convert <- function(input_file, markdown_file = "markdown_output.md", ...) {
	writeLines("Total: [placeholder_total]{custom-style=\"PlaceholderMarker\"}", markdown_file)
	invisible(markdown_file)
}

mock_convert <- function(env = parent.frame()) {
	local_mocked_bindings(
		# Same defaults as the real function, as run_workflow() reads them
		convert_markdown = function(input_file, markdown_file = "markdown_output.md", media_base_dir = ".", ...) {
			fake_convert(input_file, markdown_file)
		},
		.package = "knittogether",
		.env = env
	)
}

# Argument checks ----

test_that("run_workflow() checks its argument names before doing any work", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines("untouched", tmp)
	expect_error(run_workflow(markdown_file = tmp, heading_ofset = TRUE), "heading_ofset", class = "knittogether_error")
	expect_identical(readLines(tmp), "untouched")
	expect_error(run_workflow(bogus_one = 1, bogus_two = 2), "bogus_one.*bogus_two", class = "knittogether_error")
	expect_error(run_workflow("markdown.md"), "must be named", class = "knittogether_error")
})

test_that("run_workflow() passes each argument to every step that takes it, and each step reads the last one's file", {
	dir <- withr::local_tempdir()
	path <- function(x) file.path(dir, x)
	calls <- list()
	# Each step records what it was given. It keeps the real function's arguments, as run_workflow() reads them to
	# decide which arguments go where.
	record <- function(name, fun) {
		force(name)
		f <- function() {
			calls[[name]] <<- as.list(match.call())[-1]
			invisible("filled")
		}
		formals(f) <- formals(fun)
		f
	}
	local_mocked_bindings(
		convert_markdown = record("convert", convert_markdown),
		clean_markdown = record("clean", clean_markdown),
		replace_placeholders = record("replace", replace_placeholders),
		.package = "knittogether"
	)
	sorted <- function(x) x[sort(names(x))]

	run_workflow(
		input_file = path("d.docx"),
		markdown_file = path("w.md"),
		media_base_dir = NULL,
		pandoc_args = "--wrap=none",
		heading_offset = TRUE,
		placeholder_prefix = "knit_",
		markdown_output = path("c.md"),
		code_content = list(total = 1),
		draft_mode = FALSE,
		rounds_dir = NULL
	)
	shared <- list(
		placeholder_prefix = "knit_",
		markdown_output = path("c.md")
	)
	expect_identical(
		sorted(calls$convert),
		sorted(list(
			input_file = path("d.docx"),
			markdown_file = path("w.md"),
			media_base_dir = NULL,
			pandoc_args = "--wrap=none"
		))
	)
	expect_identical(
		sorted(calls$clean),
		sorted(c(list(markdown_file = path("w.md"), heading_offset = TRUE, clear_draft = TRUE), shared))
	)
	expect_identical(
		sorted(calls$replace),
		sorted(c(list(markdown_file = path("c.md"), code_content = list(total = 1), draft_mode = FALSE), shared))
	)

	# markdown_output_ext isn't mistaken for markdown_output
	calls <- list()
	run_workflow(
		input_file = path("d.docx"),
		markdown_file = path("w.md"),
		markdown_output_ext = "qmd",
		rounds_dir = NULL
	)
	expect_identical(sorted(calls$replace), sorted(list(markdown_file = path("w.md"), markdown_output_ext = "qmd")))
})

# Running the chain ----

test_that("run_workflow() uses the newest Word file in a folder", {
	dir <- withr::local_tempdir()
	touch_at(file.path(dir, "report_old.docx"), as.POSIXct("2026-01-01", tz = "UTC"))
	newest <- touch_at(file.path(dir, "report_new.docx"), as.POSIXct("2026-06-01", tz = "UTC"))

	seen <- NULL
	local_mocked_bindings(
		convert_markdown = function(input_file, markdown_file = "markdown_output.md", ...) {
			seen <<- input_file
			fake_convert(input_file, markdown_file)
		},
		.package = "knittogether"
	)

	suppressMessages(run_workflow(
		input_file = dir,
		markdown_file = file.path(dir, "work.md"),
		code_content = list(total = "42"),
		draft_mode = FALSE
	))
	expect_identical(normalizePath(seen), normalizePath(newest))
})

test_that("run_workflow() base_name limits which folder file is used", {
	dir <- withr::local_tempdir()
	chosen <- touch_at(file.path(dir, "report_1.docx"), as.POSIXct("2026-01-01", tz = "UTC"))
	touch_at(file.path(dir, "other.docx"), as.POSIXct("2026-06-01", tz = "UTC"))

	seen <- NULL
	local_mocked_bindings(
		convert_markdown = function(input_file, markdown_file = "markdown_output.md", ...) {
			seen <<- input_file
			fake_convert(input_file, markdown_file)
		},
		.package = "knittogether"
	)

	suppressMessages(run_workflow(
		input_file = dir,
		base_name = "report",
		markdown_file = file.path(dir, "work.md"),
		code_content = list(total = "42"),
		draft_mode = FALSE
	))
	expect_identical(normalizePath(seen), normalizePath(chosen))
})

test_that("run_workflow() fills the file clean_markdown wrote when markdown_output is set", {
	dir <- withr::local_tempdir()
	mock_convert()
	raw <- file.path(dir, "work.md")
	cleaned <- file.path(dir, "cleaned.md")

	out <- suppressMessages(run_workflow(
		input_file = file.path(dir, "draft.docx"),
		markdown_file = raw,
		markdown_output = cleaned,
		code_content = list(total = "42"),
		draft_mode = FALSE
	))
	# The replacement works on the cleaned text: the styled marker is gone
	expect_identical(out, "Total: 42")
	expect_identical(readLines(cleaned), "Total: 42")
	# The raw convert output is left as convert wrote it
	expect_identical(readLines(raw), "Total: [placeholder_total]{custom-style=\"PlaceholderMarker\"}")
})

test_that("run_workflow() overwrites the markdown in place when no markdown_output is given", {
	dir <- withr::local_tempdir()
	mock_convert()
	raw <- file.path(dir, "work.md")

	out <- suppressMessages(run_workflow(
		input_file = file.path(dir, "draft.docx"),
		markdown_file = raw,
		code_content = list(total = "42"),
		draft_mode = FALSE
	))
	expect_identical(out, "Total: 42")
	expect_identical(readLines(raw), "Total: 42")
})

test_that("run_workflow() clears the last round's draft blocks unless clear_draft = FALSE", {
	dir <- withr::local_tempdir()
	local_mocked_bindings(
		convert_markdown = function(input_file, markdown_file = "markdown_output.md", media_base_dir = ".", ...) {
			writeLines(c("Total: placeholder_start_total 41 placeholder_end_total"), markdown_file)
			invisible(markdown_file)
		},
		.package = "knittogether"
	)
	run <- function(...) {
		run_workflow(
			input_file = file.path(dir, "draft.docx"),
			markdown_file = file.path(dir, "work.md"),
			code_content = list(total = "42"),
			draft_mode = FALSE,
			rounds_dir = NULL,
			...
		)
	}

	expect_identical(run(), "Total: 42")
	# Without clearing, replace_placeholders() still reads the old block the same way and refreshes it
	expect_identical(run(clear_draft = FALSE), "Total: 42")
})

test_that("run_workflow() rerun with an markdown_output doesn't warn about writing over it", {
	skip_if_no_pandoc()
	tmp <- withr::local_tempdir()
	withr::local_dir(tmp)
	writeLines("Total placeholder_total", "in.md")
	run_pandoc(c("in.md", "-o", "draft.docx"))
	map <- placeholder_map(scalars = list(total = 1))
	run <- function() {
		suppressMessages(run_workflow(
			input_file = "draft.docx",
			markdown_file = "out.md",
			markdown_output = "filled.md",
			code_content = map
		))
	}

	expect_no_warning(run())
	expect_no_warning(out <- run())
	expect_match(paste(out, collapse = " "), "placeholder_start_total", fixed = TRUE)
})

# Round folders ----

# Every message `expr` gives, without printing them. expect_message() would catch only the first one it matches.
collect_messages <- function(expr) {
	msgs <- list()
	withCallingHandlers(expr, message = function(m) {
		msgs[[length(msgs) + 1L]] <<- m
		invokeRestart("muffleMessage")
	})
	msgs
}

# Runs the chain with convert mocked, in a temp folder. Returns the filled Markdown and the round folder it made
# (found by comparing the folders before and after, so it works for any rounds_dir). Its messages are hidden unless
# quiet = FALSE, for the tests that check them.
run_mocked <- function(
	dir,
	...,
	returned = "not really a docx",
	rounds_parent = file.path(dir, "_rounds"),
	quiet = TRUE,
	env = parent.frame()
) {
	mock_convert(env)
	writeLines(returned, file.path(dir, "draft.docx"))
	before <- list.dirs(rounds_parent, recursive = FALSE)
	run <- function() {
		run_workflow(
			input_file = file.path(dir, "draft.docx"),
			markdown_file = file.path(dir, "work.md"),
			code_content = list(total = "42"),
			draft_mode = FALSE,
			...
		)
	}
	out <- if (quiet) suppressMessages(run()) else run()
	round <- setdiff(list.dirs(rounds_parent, recursive = FALSE), before)
	list(out = out, round = if (length(round)) round else NULL)
}

test_that("run_workflow() keeps a copy of each stage in a round folder next to the markdown", {
	dir <- withr::local_tempdir()
	msgs <- collect_messages(res <- run_mocked(dir, quiet = FALSE))
	expect_true(any(vapply(msgs, inherits, NA, "knittogether_round")))
	expect_match(vapply(msgs, conditionMessage, ""), "Saved a copy of each stage", all = FALSE)

	round <- res$round
	expect_length(round, 1L)
	expect_match(basename(round), "^work_[0-9]{8}_[0-9]{6}$")
	expect_setequal(
		list.files(round),
		c("01_returned.docx", "02_converted.md", "03_cleaned.md", "04_filled.md", "report.csv")
	)

	# Each copy is the file as that step left it
	expect_identical(readLines(file.path(round, "01_returned.docx")), "not really a docx")
	expect_match(readLines(file.path(round, "02_converted.md")), "PlaceholderMarker", fixed = TRUE)
	expect_identical(readLines(file.path(round, "03_cleaned.md")), "Total: placeholder_total")
	expect_identical(readLines(file.path(round, "04_filled.md")), "Total: 42")

	# The files outside the round folder, and the value returned, are as they were without it
	expect_identical(readLines(file.path(dir, "work.md")), "Total: 42")
	expect_identical(res$out, "Total: 42")
})

test_that("run_workflow(markdown_output_ext = \"qmd\") keeps the filled .qmd and reports on it", {
	# markdown_output_ext alone once reached the code as markdown_output, through $ matching part of a name, so the filled file
	# was looked for at "qmd" and never copied into the round
	dir <- withr::local_tempdir()
	res <- run_mocked(dir, markdown_output_ext = "qmd")
	expect_identical(readLines(file.path(dir, "work.qmd")), "Total: 42")
	expect_identical(readLines(file.path(res$round, "04_filled.qmd")), "Total: 42")
	# run_mocked() fills with no draft blocks, so the report found the filled file and says there's nothing in it to check.
	# With no filled file, the stage would be "not_run" with no note.
	report <- utils::read.csv(file.path(res$round, "report.csv"))
	expect_match(report$notes[report$stage == "filled"], "filled: no draft blocks to check", fixed = TRUE)
})

test_that("run_workflow(rounds_dir = NULL) keeps no copies", {
	dir <- withr::local_tempdir()
	res <- run_mocked(dir, rounds_dir = NULL)
	expect_null(res$round)
	expect_false(dir.exists(file.path(dir, "_rounds")))
	expect_identical(readLines(file.path(dir, "work.md")), "Total: 42")
})

test_that("run_workflow() uses rounds_dir and round_name when given", {
	dir <- withr::local_tempdir()
	elsewhere <- file.path(withr::local_tempdir(), "my_rounds")
	res <- run_mocked(dir, rounds_dir = elsewhere, round_name = "first", rounds_parent = elsewhere)
	expect_identical(basename(res$round), "first")
	expect_true(file.exists(file.path(elsewhere, "first", "04_filled.md")))
})

test_that("run_workflow() checks round_name and rounds_dir", {
	dir <- withr::local_tempdir()
	expect_error(run_mocked(dir, round_name = "a/b"), "without slashes", class = "knittogether_error")
	expect_error(run_mocked(dir, rounds_dir = c("a", "b")), "single folder path", class = "knittogether_error")
})

test_that("two runs on different returned files get folders of their own, even in the same second", {
	dir <- withr::local_tempdir()
	first <- run_mocked(dir, returned = "draft one")$round
	second <- run_mocked(dir, returned = "draft two")$round
	expect_length(first, 1L)
	expect_length(second, 1L)
	expect_false(identical(first, second))
	expect_true(file.exists(file.path(first, "04_filled.md")))
	expect_true(file.exists(file.path(second, "04_filled.md")))
})

test_that("a run on the same returned file refreshes that round, removing what the earlier run made", {
	dir <- withr::local_tempdir()
	round <- run_mocked(dir)$round
	writeLines("old render", file.path(round, "05_rendered.docx"))
	writeLines("mine", file.path(round, "notes.txt"))
	csv_rows <- nrow(utils::read.csv(file.path(round, "report.csv")))

	msgs <- collect_messages(again <- run_mocked(dir, quiet = FALSE))
	expect_true(any(vapply(msgs, inherits, NA, "knittogether_round_refreshed")))
	expect_match(vapply(msgs, conditionMessage, ""), "refreshes that round", all = FALSE)
	# No new folder
	expect_null(again$round)
	expect_length(list.dirs(file.path(dir, "_rounds"), recursive = FALSE), 1L)
	# The old render is gone, files the package didn't make stay, and the CSV gains this run
	expect_false(file.exists(file.path(round, "05_rendered.docx")))
	expect_true(file.exists(file.path(round, "notes.txt")))
	expect_true(file.exists(file.path(round, "04_filled.md")))
	expect_gt(nrow(utils::read.csv(file.path(round, "report.csv"))), csv_rows)
})

test_that("run_workflow() copies the images convert saved into the round folder", {
	dir <- withr::local_tempdir()
	# convert_markdown() saves images under media_base_dir, by default the working folder
	withr::local_dir(dir)
	dir.create(file.path("media", "sub"), recursive = TRUE)
	writeBin(as.raw(1:10), file.path("media", "image1.png"))
	writeBin(as.raw(11:20), file.path("media", "sub", "image2.png"))

	round <- run_mocked(dir)$round
	expect_identical(readBin(file.path(round, "media", "image1.png"), "raw", 10), as.raw(1:10))
	expect_identical(readBin(file.path(round, "media", "sub", "image2.png"), "raw", 10), as.raw(11:20))
})

test_that("run_workflow(render = ) renders the document and copies the output into the round folder", {
	skip_if_not_installed("quarto")
	dir <- withr::local_tempdir()
	qmd <- file.path(dir, "report.qmd")
	writeLines(c("---", "format: docx", "---", "", "{{< include work.md >}}"), qmd)

	# Stands in for Quarto: writes the output next to the document, as a render would
	rendered <- NULL
	local_mocked_bindings(
		quarto_render = function(input, ...) {
			rendered <<- input
			writeLines("rendered", sub("\\.qmd$", ".docx", input))
		},
		.package = "quarto"
	)

	round <- run_mocked(dir, render = qmd)$round
	expect_identical(rendered, qmd)
	expect_identical(readLines(file.path(round, "05_rendered.docx")), "rendered")
})

test_that("run_workflow(render = ) checks the document exists, and warns if no output is found", {
	skip_if_not_installed("quarto")
	dir <- withr::local_tempdir()
	expect_error(
		run_mocked(dir, render = file.path(dir, "missing.qmd")),
		"must be the path",
		class = "knittogether_error"
	)

	qmd <- file.path(dir, "report.qmd")
	writeLines("text", qmd)
	local_mocked_bindings(quarto_render = function(input, ...) invisible(NULL), .package = "quarto")
	expect_warning(run_mocked(dir, render = qmd), "no output file was found")
})

test_that(".previous_round() finds the latest earlier round for the same document", {
	dir <- withr::local_tempdir()
	names <- c(
		"work_20261217_103000",
		"work_20261217_103000_2",
		"work_20261217_103000_10",
		"work_20261217_103001",
		"other_20261217_120000",
		"named"
	)
	for (n in names) {
		dir.create(file.path(dir, n))
	}
	prev <- function(n) {
		p <- .previous_round(file.path(dir, n))
		if (is.null(p)) NULL else basename(p)
	}

	expect_identical(prev("work_20261217_103001"), "work_20261217_103000_10")
	# Counters are compared as numbers, so _10 comes after _2
	expect_identical(prev("work_20261217_103000_10"), "work_20261217_103000_2")
	expect_identical(prev("work_20261217_103000_2"), "work_20261217_103000")
	expect_null(prev("work_20261217_103000"))
	# Rounds of another document don't count
	expect_null(prev("other_20261217_120000"))
	# A round with a name of its own follows the latest timed round
	expect_identical(prev("named"), "other_20261217_120000")
})

test_that("a conversion that fails leaves the round folder's earlier copies as they were", {
	dir <- withr::local_tempdir()
	run_mocked(dir, round_name = "first")
	round <- file.path(dir, "_rounds", "first")
	before <- sort(list.files(round))
	local_mocked_bindings(
		convert_markdown = function(input_file, markdown_file = "markdown_output.md", media_base_dir = ".", ...) {
			stop("Pandoc failed")
		}
	)
	expect_error(
		suppressMessages(run_workflow(
			input_file = file.path(dir, "draft.docx"),
			markdown_file = file.path(dir, "work.md"),
			code_content = list(total = "42"),
			round_name = "first"
		)),
		"Pandoc failed"
	)
	expect_identical(sort(list.files(round)), before)
})

test_that("a named round folder is refreshed, with a warning only if it held a different returned file", {
	dir <- withr::local_tempdir()
	run_mocked(dir, round_name = "first")
	round <- file.path(dir, "_rounds", "first")
	writeLines("old render", file.path(round, "05_rendered.docx"))
	# The same returned file: the same round, so no warning
	expect_no_warning(run_mocked(dir, round_name = "first"))
	expect_false(file.exists(file.path(round, "05_rendered.docx")))

	writeLines("old render", file.path(round, "05_rendered.docx"))
	expect_warning(
		run_mocked(dir, round_name = "first", returned = "another draft"),
		"different returned file",
		class = "knittogether_round_reused"
	)
	expect_false(file.exists(file.path(round, "05_rendered.docx")))
	expect_identical(readLines(file.path(round, "01_returned.docx")), "another draft")

	# A folder holding only your own files holds no round, so it's used without a warning and the files are kept
	mine <- file.path(dir, "_rounds", "mine")
	dir.create(mine)
	writeLines("notes", file.path(mine, "notes.txt"))
	expect_no_warning(run_mocked(dir, round_name = "mine"))
	expect_true(file.exists(file.path(mine, "notes.txt")))
	expect_true(file.exists(file.path(mine, "01_returned.docx")))
})

test_that(".previous_round() orders named rounds by when their returned file was copied in", {
	dir <- withr::local_tempdir()
	round_at <- function(name, when) {
		dir.create(file.path(dir, name))
		returned <- file.path(dir, name, "01_returned.docx")
		writeLines(name, returned)
		Sys.setFileTime(returned, as.POSIXct(when))
	}
	round_at("second", "2026-12-17 11:00:00")
	round_at("first", "2026-12-17 10:00:00")
	round_at("third", "2026-12-17 12:00:00")
	dir.create(file.path(dir, "work_20261217_113000"))
	prev <- function(n) {
		p <- .previous_round(file.path(dir, n))
		if (is.null(p)) NULL else basename(p)
	}
	# Named rounds follow each other, and a timed round in between counts by the time in its name
	expect_identical(prev("second"), "first")
	expect_identical(prev("third"), "work_20261217_113000")
	expect_null(prev("first"))
	# A timed round follows a named round that started before it, too
	expect_identical(prev("work_20261217_113000"), "second")
})

test_that("a run of named rounds compares each with the one before", {
	dir <- withr::local_tempdir()
	run_mocked(dir, round_name = "first", returned = "draft one")
	run_mocked(dir, round_name = "second", returned = "draft two")
	expect_identical(basename(.previous_round(file.path(dir, "_rounds", "second"))), "first")
})

test_that(".previous_round() skips folders holding the same returned file", {
	dir <- withr::local_tempdir()
	for (n in c("work_20261217_100000", "work_20261217_110000", "work_20261217_120000")) {
		dir.create(file.path(dir, n))
	}
	writeLines("sent to the writer", file.path(dir, "work_20261217_100000", "01_returned.docx"))
	writeLines("came back", file.path(dir, "work_20261217_110000", "01_returned.docx"))
	writeLines("came back", file.path(dir, "work_20261217_120000", "01_returned.docx"))
	expect_identical(basename(.previous_round(file.path(dir, "work_20261217_120000"))), "work_20261217_100000")
})

test_that("run_workflow() has every argument of the three steps, with the same defaults", {
	steps <- list(convert_markdown, clean_markdown, replace_placeholders)
	step_formals <- unlist(lapply(steps, formals), recursive = FALSE)
	step_formals <- step_formals[!duplicated(names(step_formals))]
	own <- formals(run_workflow)

	missing <- setdiff(names(step_formals), names(own))
	expect_identical(missing, character(), info = "Add these to run_workflow()'s signature and docs")

	# Defaults are only shown, not used (an argument is passed on only when given), but they should be right. The
	# exceptions are markdown_file, which only convert_markdown() defaults, and clear_draft, which run_workflow() turns on.
	same <- setdiff(names(step_formals), c("markdown_file", "input_file", "code_content", "clear_draft"))
	for (name in same) {
		expect_identical(own[[name]], step_formals[[name]], info = paste("default of", name))
	}
	expect_true(isTRUE(own$clear_draft))
})
