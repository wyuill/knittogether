# Helpers
test_that("a cleared draft block keeps its first placeholder, with any prefix", {
	clear <- function(inner, prefix = "placeholder_") {
		paste(.clear_draft_stream(paste("START", inner, "END"), "START", "END", prefix), collapse = "\n")
	}
	expect_identical(clear("x placeholder_a y placeholder_b"), "placeholder_a")
	expect_identical(clear("no placeholder here"), "")
	expect_identical(clear("(placeholder_test)."), "placeholder_test")
	expect_identical(clear("placeholder_x_y_123_z"), "placeholder_x_y_123_z")
	expect_identical(clear("knit_plot", "knit_"), "knit_plot")
	expect_identical(clear("placeholder_plot", "knit_"), "")
	# Regex characters in the prefix are matched literally
	expect_identical(clear("a ph.x and phax", "ph."), "ph.x")
})

# Headings ----

test_that("pptx_section_offset moves slide headings down a level, but not section headings or code", {
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines(c("# Section", "", "", "# Slide", "Body text", "```{r}", "# comment", "x <- 1", "```"), tf)
	expect_identical(
		clean_markdown(tf, pptx_section_offset = TRUE),
		c("# Section", "", "", "## Slide", "Body text", "```{r}", "# comment", "x <- 1", "```")
	)
})

test_that("heading_offset moves every heading down a level, up to level 6", {
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines(c("# H1", "## H2", "No heading", "###### H6"), tf)
	expect_identical(clean_markdown(tf, heading_offset = TRUE), c("## H1", "### H2", "No heading", "###### H6"))
})

test_that("heading_offset does not touch chunk options, code comments or YAML", {
	input <- c(
		"---",
		"# yaml comment",
		"title: x",
		"---",
		"# Heading",
		"#Not a heading",
		"```{r}",
		"#| echo: false",
		"# an R comment",
		"```",
		"~~~",
		"## also code",
		"~~~",
		"###### Six"
	)
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines(input, tf)

	expected <- input
	expected[5] <- "## Heading"
	expect_identical(clean_markdown(tf, heading_offset = TRUE), expected)
})

# clear_draft ----

test_that("clear_draft turns each draft block back into its placeholder, wherever it sits", {
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines(
		c(
			"Top",
			# Two blocks on lines of their own, one holding a chunk
			"DRAFT_CONTENT_START",
			"placeholder_a",
			"A1",
			"DRAFT_CONTENT_END",
			"Middle",
			"DRAFT_CONTENT_START",
			"placeholder_plot",
			"```{r plot, echo=FALSE}",
			"plot(1)",
			"```",
			"DRAFT_CONTENT_END",
			# Blocks inside a sentence, with punctuation straight after them
			"Total DRAFT_CONTENT_START",
			"placeholder_total",
			"42",
			"DRAFT_CONTENT_END. And a maximum DRAFT_CONTENT_START",
			"placeholder_max",
			"`r { max(df$c1) }`",
			"DRAFT_CONTENT_END.",
			# A placeholder that was never filled is left alone
			"Still placeholder_unfilled"
		),
		tf
	)

	expect_identical(
		clean_markdown(tf, clear_draft = TRUE),
		c(
			"Top",
			"placeholder_a",
			"Middle",
			"placeholder_plot",
			"Total placeholder_total. And a maximum placeholder_max.",
			"Still placeholder_unfilled"
		)
	)
	# The file is cleaned too
	expect_identical(readLines(tf)[1:2], c("Top", "placeholder_a"))
})

test_that("clear_draft works with custom draft markers and placeholder prefix, on their own lines or inline", {
	tf <- withr::local_tempfile(fileext = ".md")
	clear <- function(lines) {
		writeLines(lines, tf)
		clean_markdown(
			tf,
			clear_draft = TRUE,
			draft_mode_prefix = "<<<START>>>",
			draft_mode_suffix = "<<<END>>>",
			placeholder_prefix = "knit_"
		)
	}

	expect_identical(
		clear(c("AAA", "<<<START>>>", "knit_custom", "Extra content", "<<<END>>>", "BBB")),
		c("AAA", "knit_custom", "BBB")
	)
	expect_identical(clear(c("AAA <<<START>>>", "knit_custom", "Extra content", "<<<END>>> BBB")), "AAA knit_custom BBB")
})

test_that("clean_markdown(clear_draft = TRUE) stops on a broken block and writes nothing", {
	md <- withr::local_tempfile(fileext = ".md")
	original <- c("Before", "DRAFT_CONTENT_START", "placeholder_a", "no end here")
	writeLines(original, md)
	expect_error(
		clean_markdown(md, clear_draft = TRUE),
		"line 2: the block for placeholder_a has no DRAFT_CONTENT_END",
		class = "knittogether_error"
	)
	expect_identical(readLines(md), original)
})

test_that("clean_markdown(clear_draft = TRUE) names every kind of broken block", {
	md <- withr::local_tempfile(fileext = ".md")
	writeLines(
		c(
			"DRAFT_CONTENT_START",
			"output with its marker deleted",
			"DRAFT_CONTENT_END",
			"Stray DRAFT_CONTENT_END here.",
			"DRAFT_CONTENT_START",
			"placeholder_a",
			"1",
			"DRAFT_CONTENT_START",
			"placeholder_b",
			"2",
			"DRAFT_CONTENT_END"
		),
		md
	)
	err <- expect_error(clean_markdown(md, clear_draft = TRUE), class = "knittogether_error")
	msg <- conditionMessage(err)
	expect_match(msg, "3 broken draft blocks", fixed = TRUE)
	expect_match(msg, "line 1: a draft block with no placeholder", fixed = TRUE)
	expect_match(msg, "line 4: DRAFT_CONTENT_END with no DRAFT_CONTENT_START", fixed = TRUE)
	expect_match(msg, "line 5: a second DRAFT_CONTENT_START inside the block for placeholder_a", fixed = TRUE)
})

test_that("clean_markdown(on_problem = \"warn\") warns once and clears what it can", {
	md <- withr::local_tempfile(fileext = ".md")
	writeLines(
		c(
			"DRAFT_CONTENT_START",
			"placeholder_a",
			"1",
			"DRAFT_CONTENT_END",
			"Before",
			"DRAFT_CONTENT_START",
			"placeholder_b",
			"no end here"
		),
		md
	)
	warnings <- character()
	withCallingHandlers(clean_markdown(md, clear_draft = TRUE, on_problem = "warn"), warning = function(w) {
		warnings <<- c(warnings, conditionMessage(w))
		invokeRestart("muffleWarning")
	})
	expect_length(warnings, 1L)
	expect_match(warnings, "Cleared what could be cleared", fixed = TRUE)
	expect_identical(readLines(md), c("placeholder_a", "Before", "DRAFT_CONTENT_START", "placeholder_b", "no end here"))
})

test_that("custom draft markers with braces are shown as written in the message", {
	md <- withr::local_tempfile(fileext = ".md")
	writeLines(c("{{START}}", "placeholder_a", "1"), md)
	expect_error(
		clean_markdown(md, clear_draft = TRUE, draft_mode_prefix = "{{START}}", draft_mode_suffix = "{{END}}"),
		"has no {{END}}",
		fixed = TRUE
	)
})

# Placeholder styling ----

test_that("clear_placeholder_styling removes Word styling and formatting from placeholders", {
	tf <- withr::local_tempfile(fileext = ".md")
	cases <- c(
		"Some text [placeholder_a]{custom-style=\"PlaceholderMarker\"} more" = "Some text placeholder_a more",
		"Two: [placeholder_1]{custom-style=\"One\"} and [placeholder_2]{custom-style=\"Two\"}." = "Two: placeholder_1 and placeholder_2.",
		# Formatting tight round a placeholder, styled or not
		"^placeholder_plot^" = "placeholder_plot",
		"H~placeholder_sub~O" = "Hplaceholder_subO",
		"**[placeholder_plot]{custom-style=\"PlaceholderMarker\"}**" = "placeholder_plot",
		"*[placeholder_tab]{custom-style=\"PlaceholderMarker\"}*" = "placeholder_tab"
	)
	writeLines(names(cases), tf)
	expect_identical(clean_markdown(tf), unname(cases))

	# Only placeholders with the given prefix
	writeLines(
		c("Text [knit_plot]{custom-style=\"PlaceholderMarker\"}", "[placeholder_plot]{custom-style=\"PlaceholderMarker\"}"),
		tf
	)
	expect_identical(
		clean_markdown(tf, placeholder_prefix = "knit_"),
		c("Text knit_plot", "[placeholder_plot]{custom-style=\"PlaceholderMarker\"}")
	)
})

test_that("clear_placeholder_styling leaves everything else alone", {
	tf <- withr::local_tempfile(fileext = ".md")
	untouched <- c(
		# White space, in lists, hard breaks, code and grid tables
		"- item",
		"    - nested item",
		"Line with a hard break  ",
		"```{r}",
		"x  <-   1",
		"```",
		"+-----+-----+",
		"| a   | b   |",
		"+-----+-----+",
		# Custom styles on other text
		"[Note to readers]{custom-style=\"Callout\"}",
		"See [Key point]{custom-style=\"Emphasis\"}.",
		# A link whose text is a placeholder
		"[placeholder_a](https://example.com)",
		# Formatting that isn't tight round a placeholder
		"Some ^superscript^ text and **bold** words",
		"x^2^ then placeholder_a"
	)
	writeLines(untouched, tf)
	expect_identical(clean_markdown(tf), untouched)

	# Nothing is removed when it's turned off
	writeLines(c("^placeholder_plot^", "[placeholder_a]{custom-style=\"PlaceholderMarker\"}"), tf)
	expect_identical(
		clean_markdown(tf, clear_placeholder_styling = FALSE),
		c("^placeholder_plot^", "[placeholder_a]{custom-style=\"PlaceholderMarker\"}")
	)
})

# Citations ----

test_that("clean_citations only unescapes brackets around citations", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines(
		c(
			"Solo: \\[@ref1\\]",
			"In text: more\\[@ref1\\] text",
			"Group: \\[see @a; @b, p. 3\\]",
			"In text: \\@smith2020 says",
			"Not a citation: \\[1\\] and a\\] bracket"
		),
		tmp
	)

	out <- clean_markdown(tmp, clean_citations = TRUE)
	expect_equal(
		out,
		c(
			"Solo: [@ref1]",
			"In text: more[@ref1] text",
			"Group: [see @a; @b, p. 3]",
			"In text: @smith2020 says",
			"Not a citation: \\[1\\] and a\\] bracket"
		)
	)
})

# Combined behaviour ----

test_that("all cleaning steps work together", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines(
		c(
			"# Section title",
			"",
			"",
			"# A normal heading",
			"Some text\\[@cite\\].",
			"",
			"Inline example DRAFT_CONTENT_START",
			"[placeholder_value]{custom-style=\"PlaceholderMarker\"}",
			"99",
			"DRAFT_CONTENT_END and more text."
		),
		tmp
	)

	out <- clean_markdown(
		tmp,
		clean_citations = TRUE,
		heading_offset = TRUE,
		pptx_section_offset = TRUE,
		clear_draft = TRUE,
		clear_placeholder_styling = TRUE
	)
	expect_identical(
		out,
		c(
			"## Section title",
			"",
			"",
			# Moved down by both offsets
			"### A normal heading",
			"Some text[@cite].",
			"",
			"Inline example placeholder_value and more text."
		)
	)
})

test_that("clean_markdown() keeps blank lines at the end of the file", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines(c("DRAFT_CONTENT_START", "placeholder_a", "1", "DRAFT_CONTENT_END", "", ""), tmp)
	expect_identical(clean_markdown(tmp, clear_draft = TRUE, criticmarkup = "accept"), c("placeholder_a", "", ""))
})
