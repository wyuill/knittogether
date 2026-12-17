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

test_that("run_workflow() errors on an unrecognised argument name before doing any work", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines("untouched", tmp)
	expect_error(run_workflow(markdown_file = tmp, heading_ofset = TRUE), "heading_ofset", class = "knittogether_error")
	expect_identical(readLines(tmp), "untouched")
})

test_that("run_workflow() reports every unrecognised name", {
	expect_error(run_workflow(bogus_one = 1, bogus_two = 2), "bogus_one.*bogus_two", class = "knittogether_error")
})

test_that("run_workflow() requires named arguments", {
	expect_error(run_workflow("markdown.md"), "must be named", class = "knittogether_error")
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

	run_workflow(
		input_file = dir,
		markdown_file = file.path(dir, "work.md"),
		code_content = list(total = "42"),
		draft_mode = FALSE,
		marker_mode = "off"
	)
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

	run_workflow(
		input_file = dir,
		base_name = "report",
		markdown_file = file.path(dir, "work.md"),
		code_content = list(total = "42"),
		draft_mode = FALSE,
		marker_mode = "off"
	)
	expect_identical(normalizePath(seen), normalizePath(chosen))
})

test_that("run_workflow() fills the file clean_markdown wrote when output_file is set", {
	dir <- withr::local_tempdir()
	mock_convert()
	raw <- file.path(dir, "work.md")
	cleaned <- file.path(dir, "cleaned.md")

	out <- run_workflow(
		input_file = file.path(dir, "draft.docx"),
		markdown_file = raw,
		output_file = cleaned,
		code_content = list(total = "42"),
		draft_mode = FALSE,
		marker_mode = "off"
	)
	# The replacement works on the cleaned text: the styled marker is gone
	expect_identical(out, "Total: 42")
	expect_identical(readLines(cleaned), "Total: 42")
	# The raw convert output is left as convert wrote it
	expect_true(any(grepl("PlaceholderMarker", readLines(raw), fixed = TRUE)))
})

test_that("run_workflow() overwrites the markdown in place when no output_file is given", {
	dir <- withr::local_tempdir()
	mock_convert()
	raw <- file.path(dir, "work.md")

	out <- run_workflow(
		input_file = file.path(dir, "draft.docx"),
		markdown_file = raw,
		code_content = list(total = "42"),
		draft_mode = FALSE,
		marker_mode = "off"
	)
	expect_identical(out, "Total: 42")
	expect_identical(readLines(raw), "Total: 42")
})

test_that("run_workflow() clears the last round's draft blocks unless clear_draft = FALSE", {
	dir <- withr::local_tempdir()
	local_mocked_bindings(
		convert_markdown = function(input_file, markdown_file = "markdown_output.md", media_base_dir = ".", ...) {
			writeLines(c("Total: DRAFT_CONTENT_START placeholder_total 41 DRAFT_CONTENT_END"), markdown_file)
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
			marker_mode = "off",
			rounds_dir = NULL,
			...
		)
	}

	expect_identical(run(), "Total: 42")
	# Without clearing, the old block stays and the placeholder inside it is filled in place
	expect_identical(run(clear_draft = FALSE), "Total: DRAFT_CONTENT_START 42 41 DRAFT_CONTENT_END")
})

test_that("run_workflow(overwrite = FALSE) runs when its files don't exist yet, and stops when they do", {
	skip_if_not(pandoc::pandoc_available())
	tmp <- withr::local_tempdir()
	withr::local_dir(tmp)
	writeLines("Total placeholder_total", "in.md")
	pandoc::pandoc_run(c("in.md", "-o", "draft.docx"))
	map <- placeholder_map(scalars = list(total = 1))

	out <- run_workflow(input_file = "draft.docx", markdown_file = "out.md", overwrite = FALSE, code_content = map)
	expect_match(paste(out, collapse = " "), "DRAFT_CONTENT_START", fixed = TRUE)

	expect_error(
		run_workflow(input_file = "draft.docx", markdown_file = "out.md", overwrite = FALSE, code_content = map),
		"already exists",
		class = "knittogether_error"
	)
})

# Round folders ----

# Runs the chain with convert mocked, in a temp folder. Returns the filled Markdown and the round folder it made
# (found by comparing the folders before and after, so it works for any rounds_dir).
run_mocked <- function(dir, ..., rounds_parent = file.path(dir, "_rounds"), env = parent.frame()) {
	mock_convert(env)
	writeLines("not really a docx", file.path(dir, "draft.docx"))
	before <- list.dirs(rounds_parent, recursive = FALSE)
	out <- run_workflow(
		input_file = file.path(dir, "draft.docx"),
		markdown_file = file.path(dir, "work.md"),
		code_content = list(total = "42"),
		draft_mode = FALSE,
		marker_mode = "off",
		...
	)
	round <- setdiff(list.dirs(rounds_parent, recursive = FALSE), before)
	list(out = out, round = if (length(round)) round else NULL)
}

test_that("run_workflow() keeps a copy of each stage in a round folder next to the markdown", {
	dir <- withr::local_tempdir()
	expect_message(res <- run_mocked(dir), "Saved a copy of each stage", class = "knittogether_round")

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

test_that("run_workflow() stops before writing into a named round folder that has files, with overwrite = FALSE", {
	dir <- withr::local_tempdir()
	run_mocked(dir, round_name = "first")
	unlink(file.path(dir, "work.md"))
	expect_error(
		run_mocked(dir, round_name = "first", overwrite = FALSE),
		"already has files",
		class = "knittogether_error"
	)
	expect_error(run_mocked(dir, round_name = "a/b"), "without slashes", class = "knittogether_error")
	expect_error(run_mocked(dir, rounds_dir = c("a", "b")), "single folder path", class = "knittogether_error")
})

test_that("two runs straight after each other get folders of their own", {
	dir <- withr::local_tempdir()
	first <- run_mocked(dir)$round
	second <- run_mocked(dir)$round
	expect_length(first, 1L)
	expect_length(second, 1L)
	expect_false(identical(first, second))
	expect_true(file.exists(file.path(first, "04_filled.md")))
	expect_true(file.exists(file.path(second, "04_filled.md")))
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
	expect_error(run_mocked(dir, render = file.path(dir, "missing.qmd")), "must be the path", class = "knittogether_error")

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
	for (n in names) dir.create(file.path(dir, n))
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
