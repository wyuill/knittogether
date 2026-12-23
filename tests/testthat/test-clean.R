# Helpers
test_that("a cleared draft block becomes the placeholder its fences name, with any prefix", {
	clear <- function(text, prefix = "placeholder_") paste(.clear_draft_stream(text, prefix), collapse = "\n")
	expect_identical(clear("placeholder_start_a x placeholder_b y placeholder_end_a"), "placeholder_a")
	expect_identical(clear("(placeholder_start_test 1 placeholder_end_test)."), "(placeholder_test).")
	expect_identical(clear("placeholder_start_x_y_123_z 1 placeholder_end_x_y_123_z"), "placeholder_x_y_123_z")
	# An empty pair is a placeholder the writer typed as fences
	expect_identical(clear("placeholder_start_n placeholder_end_n"), "placeholder_n")
	expect_identical(clear("knit_start_plot 1 knit_end_plot", "knit_"), "knit_plot")
	expect_identical(clear("placeholder_start_plot 1 placeholder_end_plot", "knit_"), "placeholder_start_plot 1 placeholder_end_plot")
	# Regex characters in the prefix are matched literally
	expect_identical(clear("ph.start_x 1 ph.end_x and phastart_y 2 phaend_y", "ph."), "ph.x and phastart_y 2 phaend_y")
	# A prefix that itself ends in "start" is read from after the whole prefix
	expect_identical(clear("my_startstart_a 1 my_startend_a", "my_start"), "my_starta")
})

test_that("clearing leaves a link whose text is a placeholder alone, and removes a style span", {
	clear <- function(text) paste(.clear_draft_stream(text, "placeholder_"), collapse = "\n")
	expect_identical(clear("See [placeholder_x](https://example.org)."), "See [placeholder_x](https://example.org).")
	expect_identical(clear("See [placeholder_x][ref]."), "See [placeholder_x][ref].")
	expect_identical(clear("See [placeholder_x]{custom-style=\"Strong\"}."), "See placeholder_x.")
})

test_that("blocks written by earlier versions, with DRAFT_CONTENT fences and a marker, are cleared", {
	clear <- function(text) paste(.clear_draft_stream(text, "placeholder_"), collapse = "\n")
	expect_identical(
		clear("Total DRAFT_CONTENT_START [placeholder_total]{custom-style=\"PlaceholderMarker\"} 42 DRAFT_CONTENT_END."),
		"Total placeholder_total."
	)
	expect_identical(
		clear(c("DRAFT_CONTENT_START", "placeholder_plot", "```{r}", "plot(1)", "```", "DRAFT_CONTENT_END")),
		"placeholder_plot"
	)
	# With no marker there's no telling which placeholder it was, so it's left as it is
	expect_identical(clear("DRAFT_CONTENT_START 42 DRAFT_CONTENT_END"), "DRAFT_CONTENT_START 42 DRAFT_CONTENT_END")
})

test_that("an earlier version's block with no marker, or a stray end, stops clearing", {
	md <- withr::local_tempfile(fileext = ".md")
	original <- c("DRAFT_CONTENT_START", "42", "DRAFT_CONTENT_END", "", "Text DRAFT_CONTENT_END")
	writeLines(original, md)
	err <- expect_error(clean_markdown(md, clear_draft = TRUE), class = "knittogether_error")
	expect_match(conditionMessage(err), "line 1: a DRAFT_CONTENT_START block .* has no placeholder in it")
	expect_match(conditionMessage(err), "line 5: DRAFT_CONTENT_END .* with no DRAFT_CONTENT_START")
	expect_identical(readLines(md), original)
	expect_identical(suppressMessages(check_drafts(md))$issue, c("old-format", "old-format"))
})

test_that("an earlier version's block that lost its end stops clearing, rather than taking the text after it", {
	md <- withr::local_tempfile(fileext = ".md")
	original <- c(
		"DRAFT_CONTENT_START [placeholder_a]{custom-style=\"PlaceholderMarker\"} 42",
		"",
		"The writer's own paragraph.",
		"",
		"DRAFT_CONTENT_START [placeholder_b]{custom-style=\"PlaceholderMarker\"} 7 DRAFT_CONTENT_END"
	)
	writeLines(original, md)
	expect_error(clean_markdown(md, clear_draft = TRUE), "line 1: another start fence inside the block for placeholder_a")
	expect_identical(readLines(md), original)
	suppressWarnings(clean_markdown(md, clear_draft = TRUE, on_problem = "warn"))
	expect_true("The writer's own paragraph." %in% readLines(md))
	# One at the very end of the file is broken too
	expect_match(
		.draft_problems("DRAFT_CONTENT_START [placeholder_a]{custom-style=\"PlaceholderMarker\"} 42", "placeholder_"),
		"has no placeholder_end_a"
	)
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
			"placeholder_start_a",
			"A1",
			"placeholder_end_a",
			"Middle",
			"placeholder_start_plot",
			"```{r plot, echo=FALSE}",
			"plot(1)",
			"```",
			"placeholder_end_plot",
			# Blocks inside a sentence, with punctuation straight after them
			"Total placeholder_start_total 42 placeholder_end_total. And a maximum placeholder_start_max",
			"`r { max(df$c1) }`",
			"placeholder_end_max.",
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

test_that("clear_draft works with a custom placeholder prefix, on their own lines or inline", {
	tf <- withr::local_tempfile(fileext = ".md")
	clear <- function(lines) {
		writeLines(lines, tf)
		clean_markdown(tf, clear_draft = TRUE, placeholder_prefix = "knit_")
	}

	expect_identical(
		clear(c("AAA", "knit_start_custom", "Extra content", "knit_end_custom", "BBB")),
		c("AAA", "knit_custom", "BBB")
	)
	expect_identical(clear(c("AAA knit_start_custom", "Extra content", "knit_end_custom BBB")), "AAA knit_custom BBB")
})

test_that("clear_draft removes Word styling from fences before clearing", {
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines("Total **placeholder_start_total** 42 [placeholder_end_total]{custom-style=\"Strong\"}.", tf)
	expect_identical(clean_markdown(tf, clear_draft = TRUE), "Total placeholder_total.")
})

test_that("clean_markdown(clear_draft = TRUE) stops on a broken block and writes nothing", {
	md <- withr::local_tempfile(fileext = ".md")
	original <- c("Before", "placeholder_start_a", "no end here")
	writeLines(original, md)
	expect_error(
		clean_markdown(md, clear_draft = TRUE),
		"line 2: the block for placeholder_a has no placeholder_end_a",
		class = "knittogether_error"
	)
	expect_identical(readLines(md), original)
})

test_that("clean_markdown(clear_draft = TRUE) names every kind of broken block", {
	md <- withr::local_tempfile(fileext = ".md")
	writeLines(
		c(
			"placeholder_start_x",
			"output whose end fence was retyped",
			"placeholder_end_y",
			"Stray placeholder_end_z here.",
			"placeholder_start_a",
			"1",
			"placeholder_start_b",
			"2",
			"placeholder_end_a"
		),
		md
	)
	err <- expect_error(clean_markdown(md, clear_draft = TRUE), class = "knittogether_error")
	msg <- conditionMessage(err)
	expect_match(msg, "3 broken draft blocks", fixed = TRUE)
	expect_match(msg, "line 1: the block for placeholder_x ends with placeholder_end_y instead of placeholder_end_x", fixed = TRUE)
	expect_match(msg, "line 4: placeholder_end_z with no placeholder_start_z", fixed = TRUE)
	expect_match(msg, "line 5: another start fence inside the block for placeholder_a", fixed = TRUE)
})

test_that("clean_markdown(on_problem = \"warn\") warns once and clears what it can", {
	md <- withr::local_tempfile(fileext = ".md")
	writeLines(
		c("placeholder_start_a", "1", "placeholder_end_a", "Before", "placeholder_start_b", "no end here"),
		md
	)
	warnings <- character()
	withCallingHandlers(clean_markdown(md, clear_draft = TRUE, on_problem = "warn"), warning = function(w) {
		warnings <<- c(warnings, conditionMessage(w))
		invokeRestart("muffleWarning")
	})
	expect_length(warnings, 1L)
	expect_match(warnings, "Cleared what could be cleared", fixed = TRUE)
	expect_identical(readLines(md), c("placeholder_a", "Before", "placeholder_start_b", "no end here"))
})

test_that("on_problem = \"warn\" leaves a block with a second start inside it, so the writer's text in it stays", {
	md <- withr::local_tempfile(fileext = ".md")
	original <- c("placeholder_start_a", "1", "Writer's text placeholder_start_b", "placeholder_end_a")
	writeLines(original, md)
	suppressWarnings(clean_markdown(md, clear_draft = TRUE, on_problem = "warn"))
	expect_identical(readLines(md), original)
})

test_that("clear_draft keeps a placeholder's styling when clear_placeholder_styling = FALSE", {
	md <- withr::local_tempfile(fileext = ".md")
	writeLines(c("A [placeholder_x]{custom-style=\"Mine\"} here.", "**placeholder_start_y** 3 **placeholder_end_y**"), md)
	expect_identical(
		clean_markdown(md, clear_draft = TRUE, clear_placeholder_styling = FALSE),
		c("A [placeholder_x]{custom-style=\"Mine\"} here.", "**placeholder_y**")
	)
})

test_that("a prefix with braces is shown as written in the message", {
	md <- withr::local_tempfile(fileext = ".md")
	writeLines(c("{k}start_a", "1"), md)
	expect_error(clean_markdown(md, clear_draft = TRUE, placeholder_prefix = "{k}"), "has no {k}end_a", fixed = TRUE)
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
		"*[placeholder_tab]{custom-style=\"PlaceholderMarker\"}*" = "placeholder_tab",
		# Word highlighting
		"[placeholder_hi]{.mark}" = "placeholder_hi"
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
		# A bookmark that links may point to
		"[placeholder_b]{#results}",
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
