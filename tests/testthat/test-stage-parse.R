# .parse_stage() reads one stage of a round. These tests work on hand-written Markdown, so they need no Pandoc.

marker <- function(id) sprintf("[placeholder_%s]{custom-style=\"PlaceholderMarker\"}", id)

test_that("each occurrence gets a row, and repeats are numbered in order", {
	res <- .parse_stage(c("A placeholder_total and placeholder_plot.", "", "Again placeholder_total."))
	expect_identical(res$token, c("placeholder_total", "placeholder_plot", "placeholder_total"))
	expect_identical(res$id, c("total", "plot", "total"))
	expect_identical(res$occurrence, c(1L, 1L, 2L))
	expect_identical(res$line, c(1L, 1L, 3L))
	expect_true(all(is.na(res$block)))
})

test_that("an identifier that only starts like a placeholder isn't matched inside a longer word", {
	res <- .parse_stage("my_placeholder_x and placeholder_y")
	expect_identical(res$token, "placeholder_y")
})

test_that("an intact chunk block and an inline block are read with their marker and output", {
	lines <- c(
		"Total: DRAFT_CONTENT_START",
		marker("total"),
		"32",
		"DRAFT_CONTENT_END.",
		"",
		"DRAFT_CONTENT_START",
		marker("plot"),
		"![Weight against mpg](media/image1.png){width=5in}",
		"DRAFT_CONTENT_END",
		"",
		paste("One line: DRAFT_CONTENT_START", marker("n"), "7 DRAFT_CONTENT_END")
	)
	res <- .parse_stage(lines)
	expect_identical(res$token, c("placeholder_total", "placeholder_plot", "placeholder_n"))
	expect_identical(res$block, 1:3)
	expect_true(all(res$is_marker))
	expect_true(all(res$marker_first))
	expect_identical(res$problem, c("", "", ""))
	expect_identical(res$output_text[c(1, 3)], c("32", "7"))
	expect_identical(res$image, c(NA, "media/image1.png", NA))
	expect_identical(res$caption, c(NA, "Weight against mpg", NA))
})

test_that("each broken-block case from check_markers() is reported", {
	no_placeholder <- .parse_stage(c("DRAFT_CONTENT_START", "output with no marker", "DRAFT_CONTENT_END"))
	expect_identical(no_placeholder$token, NA_character_)
	expect_identical(no_placeholder$problem, "no-placeholder")
	expect_identical(no_placeholder$output_text, "output with no marker")

	no_end <- .parse_stage(c("DRAFT_CONTENT_START", marker("a"), "1", "", "After."))
	expect_identical(no_end$problem, "start-without-end")

	nested <- .parse_stage(c(
		"DRAFT_CONTENT_START",
		marker("a"),
		"1",
		"DRAFT_CONTENT_START",
		marker("b"),
		"2",
		"DRAFT_CONTENT_END"
	))
	# The second start is swallowed into the first block, and only its first placeholder is the marker
	expect_identical(nested$token, c("placeholder_a", "placeholder_b"))
	expect_identical(nested$block, c(1L, 1L))
	expect_identical(nested$is_marker, c(TRUE, FALSE))
	expect_identical(unique(nested$problem), "nested-start")

	stray <- .parse_stage(c("Text DRAFT_CONTENT_END more."))
	expect_identical(stray$token, NA_character_)
	expect_identical(stray$problem, "end-without-start")
})

test_that("a marker that isn't first in its block is flagged", {
	res <- .parse_stage(c("DRAFT_CONTENT_START", "32", marker("total"), "DRAFT_CONTENT_END"))
	expect_false(res$marker_first)
	expect_identical(res$output_text, "32")
})

test_that("the heading path is recorded, including text before the first heading", {
	res <- .parse_stage(c(
		"Intro placeholder_a.",
		"# Results {#results}",
		"## Fuel economy",
		"placeholder_b",
		"### Detail ###",
		"placeholder_c",
		"## Weight",
		"placeholder_d",
		"```r",
		"# not a heading placeholder_e",
		"```"
	))
	expect_identical(
		res$heading,
		c("", "Results › Fuel economy", "Results › Fuel economy › Detail", "Results › Weight", "Results › Weight")
	)
})

test_that("slide titles in converted PowerPoint give the heading path", {
	res <- .parse_stage(c("## Slide one", "", "placeholder_a", "", "## Slide two", "", "placeholder_b"))
	expect_identical(res$heading, c("Slide one", "Slide two"))
})

test_that("context is the text either side, the same whether the placeholder is bare or in a block", {
	bare <- .parse_stage(c("The average was", "placeholder_mpg miles", "per gallon."))
	filled <- .parse_stage(c(
		"The average was DRAFT_CONTENT_START",
		marker("mpg"),
		"21.1",
		"DRAFT_CONTENT_END miles",
		"per gallon."
	))
	expect_identical(bare$context_before, "The average was")
	expect_identical(bare$context_after, "miles per gallon.")
	expect_identical(filled$context_before, bare$context_before)
	expect_identical(filled$context_after, bare$context_after)
})

test_that("a neighbouring block's output doesn't change the context", {
	one <- .parse_stage(c("Before DRAFT_CONTENT_START", marker("a"), "1", "DRAFT_CONTENT_END then placeholder_b after."))
	two <- .parse_stage(c(
		"Before DRAFT_CONTENT_START",
		marker("a"),
		"a much longer output",
		"DRAFT_CONTENT_END then placeholder_b after."
	))
	expect_identical(one$context_before[2], two$context_before[2])
	expect_identical(one$context_before[2], "Before placeholder_a then")
})

test_that("context is cut to whole words", {
	res <- .parse_stage(paste(strrep("word ", 20), "placeholder_x", strrep(" more", 20)), context_chars = 12L)
	expect_match(res$context_before, "^(word ?)+$")
	expect_match(res$context_after, "^(more ?)+$")
})

test_that("tracked changes over a placeholder are recorded", {
	res <- .parse_stage(c(
		"Gone {--placeholder_a--}, added {++placeholder_b++}, swapped {~~placeholder_c~>placeholder_d~~}, kept placeholder_e."
	))
	expect_identical(res$token, paste0("placeholder_", c("a", "b", "c", "d", "e")))
	expect_identical(res$tracked, c("deleted", "inserted", "deleted", "inserted", ""))
})

test_that("a custom prefix and custom draft markers work", {
	res <- .parse_stage(
		c("BEGIN_R", "[knit_total]{custom-style=\"PlaceholderMarker\"}", "5", "END_R", "and placeholder_x"),
		placeholder_prefix = "knit_",
		draft_mode_prefix = "BEGIN_R",
		draft_mode_suffix = "END_R"
	)
	expect_identical(res$token, "knit_total")
	expect_identical(res$id, "total")
	expect_identical(res$output_text, "5")
})

test_that("the image picked up is the one inside the block", {
	res <- .parse_stage(c(
		"![outside](media/outside.png)",
		"",
		"DRAFT_CONTENT_START",
		marker("plot"),
		"![inside](<media/with space.png>)",
		"DRAFT_CONTENT_END"
	))
	expect_identical(res$image, "media/with space.png")
	res <- .parse_stage(c(
		"![outside](media/outside.png) placeholder_bare",
		"DRAFT_CONTENT_START",
		marker("plot"),
		"![inside](media/inside.png)",
		"DRAFT_CONTENT_END"
	))
	expect_identical(res$image, c(NA, "media/inside.png"))
})

test_that("a document with no placeholders gives no rows, with the usual columns", {
	res <- .parse_stage(c("# Title", "", "Just text."))
	expect_identical(nrow(res), 0L)
	expect_identical(names(res), names(.empty_stage()))
})
