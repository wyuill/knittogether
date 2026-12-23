# .parse_stage() reads one stage of a round. These tests work on hand-written Markdown, so they need no Pandoc.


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

test_that("an intact chunk block and an inline block are read with their output", {
	lines <- c(
		"Total: placeholder_start_total",
		"32",
		"placeholder_end_total.",
		"",
		"placeholder_start_plot",
		"![Weight against mpg](media/image1.png){width=5in}",
		"placeholder_end_plot",
		"",
		"One line: placeholder_start_n 7 placeholder_end_n"
	)
	res <- .parse_stage(lines)
	expect_identical(res$token, c("placeholder_total", "placeholder_plot", "placeholder_n"))
	expect_identical(res$block, 1:3)
	expect_identical(res$line, c(1L, 5L, 9L))
	expect_identical(res$problem, c("", "", ""))
	expect_identical(res$output_text[c(1, 3)], c("32", "7"))
	expect_identical(res$image, c(NA, "media/image1.png", NA))
	expect_identical(res$caption, c(NA, "Weight against mpg", NA))
})

test_that("each broken-block case from check_drafts() is reported", {
	mismatched <- .parse_stage(c("placeholder_start_a", "output", "placeholder_end_b"))
	expect_identical(mismatched$token, "placeholder_a")
	expect_identical(mismatched$problem, "mismatched-end")
	expect_identical(mismatched$end_token, "placeholder_b")

	no_end <- .parse_stage(c("placeholder_start_a", "1", "", "After placeholder_b."))
	expect_identical(no_end$token, c("placeholder_a", "placeholder_b"))
	expect_identical(no_end$problem, c("start-without-end", ""))

	# The second start is swallowed into the first block, and the block takes the first start's placeholder
	nested <- .parse_stage(c("placeholder_start_a", "1", "placeholder_start_b", "2", "placeholder_end_a"))
	expect_identical(nested$token, "placeholder_a")
	expect_identical(nested$problem, "nested-start")
	expect_identical(nested$output_text, "1 placeholder_start_b 2")

	stray <- .parse_stage("Text placeholder_end_x more.")
	expect_identical(stray$token, "placeholder_x")
	expect_true(is.na(stray$block))
	expect_identical(stray$problem, "end-without-start")
})

test_that("an empty pair is a block with no output, and a bare placeholder inside a block is content", {
	res <- .parse_stage(c("placeholder_start_a placeholder_end_a", "placeholder_start_b see placeholder_c placeholder_end_b"))
	expect_identical(res$token, c("placeholder_a", "placeholder_b"))
	expect_identical(res$output_text, c("", "see placeholder_c"))
	expect_true(is.na(res$fingerprint[1]))
})

test_that("old-style blocks, with DRAFT_CONTENT fences and a marker, are read as blocks", {
	res <- .parse_stage(c(
		"Total: DRAFT_CONTENT_START [placeholder_total]{custom-style=\"PlaceholderMarker\"} 32 DRAFT_CONTENT_END.",
		"",
		"Next line"
	))
	expect_identical(res$token, "placeholder_total")
	expect_identical(res$block, 1L)
	expect_identical(res$output_text, "32")
	expect_identical(res$line, 1L)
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
		"The average was placeholder_start_mpg",
		"21.1",
		"placeholder_end_mpg miles",
		"per gallon."
	))
	expect_identical(bare$context_before, "The average was")
	expect_identical(bare$context_after, "miles per gallon.")
	expect_identical(filled$context_before, bare$context_before)
	expect_identical(filled$context_after, bare$context_after)
})

test_that("a neighbouring block's output doesn't change the context", {
	one <- .parse_stage(c("Before placeholder_start_a 1 placeholder_end_a then placeholder_b after."))
	two <- .parse_stage(c("Before placeholder_start_a", "a much longer output", "placeholder_end_a then placeholder_b after."))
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

test_that("a custom prefix works, and styling on a fence is ignored", {
	res <- .parse_stage(
		c("[knit_start_total]{custom-style=\"Strong\"}", "5", "knit_end_total", "and placeholder_start_x 1 placeholder_end_x"),
		placeholder_prefix = "knit_"
	)
	expect_identical(res$token, "knit_total")
	expect_identical(res$id, "total")
	expect_identical(res$output_text, "5")
})

test_that("a figure's caption is read from under the image when it has no alt text, as Quarto writes it in Word", {
	res <- .parse_stage(c(
		"placeholder_start_plot",
		"",
		"+:---------------------------------------------------------:+",
		"| ![](media/rId9.png){width=\"5.05in\"                      |",
		"| height=\"4.04in\"}                                        |",
		"|                                                           |",
		"| Figure 1: Weight against mpg                              |",
		"+-----------------------------------------------------------+",
		"",
		"placeholder_end_plot"
	))
	expect_identical(res$image, "media/rId9.png")
	expect_identical(res$caption, "Figure 1: Weight against mpg")
	# Alt text, when there is some, wins
	expect_identical(.parse_stage("placeholder_start_p ![Fuel use](a.png) placeholder_end_p")$caption, "Fuel use")
})

test_that("bold or superscript on a fence isn't read as part of the output", {
	res <- .parse_stage(c("**placeholder_start_a** 1", "**placeholder_end_a**", "^placeholder_start_b^ 2 ^placeholder_end_b^"))
	expect_identical(res$output_text, c("1", "2"))
	expect_identical(res$fingerprint[1], .parse_stage("placeholder_start_a 1 placeholder_end_a")$fingerprint)
})

test_that("the image picked up is the one inside the block", {
	res <- .parse_stage(c(
		"![outside](media/outside.png)",
		"",
		"placeholder_start_plot",
		"![inside](<media/with space.png>)",
		"placeholder_end_plot"
	))
	expect_identical(res$image, "media/with space.png")
	res <- .parse_stage(c(
		"![outside](media/outside.png) placeholder_bare",
		"placeholder_start_plot",
		"![inside](media/inside.png)",
		"placeholder_end_plot"
	))
	expect_identical(res$image, c(NA, "media/inside.png"))
})

test_that("a document with no placeholders gives no rows, with the usual columns", {
	res <- .parse_stage(c("# Title", "", "Just text."))
	expect_identical(nrow(res), 0L)
	expect_identical(names(res), names(.empty_stage()))
})
