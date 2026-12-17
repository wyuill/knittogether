# Helpers
test_that(".extract_placeholder extracts correctly", {
	# simple
	expect_equal(.extract_placeholder("This has placeholder_abc123 inside"), "placeholder_abc123")

	# multiple placeholders → extract first
	expect_equal(.extract_placeholder("x placeholder_a y placeholder_b"), "placeholder_a")

	# no placeholder → NA
	expect_true(is.na(.extract_placeholder("no token here")))

	# punctuation adjacent
	expect_equal(.extract_placeholder("prefix (placeholder_test)."), "placeholder_test")

	# underscores and digits
	expect_equal(.extract_placeholder("placeholder_x_y_123_z"), "placeholder_x_y_123_z")
})

test_that(".extract_placeholder supports custom prefix", {
	expect_equal(.extract_placeholder("This has knit_plot inside", placeholder_prefix = "knit_"), "knit_plot")
	expect_true(is.na(.extract_placeholder("This has placeholder_plot inside", placeholder_prefix = "knit_")))
	# Regex characters in the prefix are matched literally
	expect_equal(.extract_placeholder("a ph.x and phax", placeholder_prefix = "ph."), "ph.x")
})

# Clean

test_that("clean errors if file does not exist", {
	expect_error(clean_markdown("no_such_file.md"), class = "knittogether_error")
})

test_that("clean returns invisible cleaned text", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines("Hello", tmp)

	res <- expect_invisible(clean_markdown(tmp))
	expect_type(res, "character")
})

# Citations ----
#  pptx_section_offset ----
test_that("pptx_section_offset bumps headings for normal slides", {
	# A slide heading followed by content → becomes ## heading
	tmp <- withr::local_tempfile(fileext = ".md")

	writeLines(c("# Slide Title", "", "Some body text"), tmp)

	out <- clean_markdown(tmp, pptx_section_offset = TRUE)
	expect_equal(out[1], "## Slide Title")
})

test_that("pptx_section_offset leaves section-only slides untouched", {
	# Title only → intended to remain level 1
	tmp <- withr::local_tempfile(fileext = ".md")

	writeLines(c("# Section Title", "", ""), tmp)

	out <- clean_markdown(tmp, pptx_section_offset = TRUE)
	expect_equal(out[1], "# Section Title")
})

# heading_offset ----
test_that("`heading_offset = all` increments headings by one", {
	tmp <- withr::local_tempfile(fileext = ".md")

	writeLines(c("# H1", "## H2", "No heading", "###### H6"), tmp)

	out <- clean_markdown(tmp, heading_offset = TRUE)

	expect_equal(out[1], "## H1") # 1 → 2
	expect_equal(out[2], "### H2") # 2 → 3
	expect_equal(out[3], "No heading") # unchanged
	expect_equal(out[4], "###### H6") # capped at level 6
})

test_that("clear_draft works with custom draft markers, on their own lines or inline", {
	tmp <- withr::local_tempfile(fileext = ".md")
	markers <- list(draft_mode_prefix = "<<<START>>>", draft_mode_suffix = "<<<END>>>")
	clear <- function(lines) {
		writeLines(lines, tmp)
		do.call(clean_markdown, c(list(tmp, clear_draft = TRUE), markers))
	}

	expect_equal(
		clear(c("AAA", "<<<START>>>", "placeholder_custom", "Extra content", "<<<END>>>", "BBB")),
		c("AAA", "placeholder_custom", "BBB")
	)
	expect_equal(
		clear(c("AAA <<<START>>>", "placeholder_custom", "Extra content", "<<<END>>> BBB")),
		"AAA placeholder_custom BBB"
	)
})

test_that("clear_draft handles multiple draft blocks independently", {
	tmp <- withr::local_tempfile(fileext = ".md")

	writeLines(
		c(
			"Top",
			"DRAFT_CONTENT_START",
			"placeholder_a",
			"A1",
			"DRAFT_CONTENT_END",
			"Middle",
			"DRAFT_CONTENT_START",
			"placeholder_b",
			"B1",
			"DRAFT_CONTENT_END",
			"Bottom"
		),
		tmp
	)

	clean_markdown(tmp, clear_draft = TRUE)

	result <- readLines(tmp)

	expect_equal(result, c("Top", "placeholder_a", "Middle", "placeholder_b", "Bottom"))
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
			"DRAFT_CONTENT_START", "output with its marker deleted", "DRAFT_CONTENT_END",
			"Stray DRAFT_CONTENT_END here.",
			"DRAFT_CONTENT_START", "placeholder_a", "1", "DRAFT_CONTENT_START", "placeholder_b", "2", "DRAFT_CONTENT_END"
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
	writeLines(c("DRAFT_CONTENT_START", "placeholder_a", "1", "DRAFT_CONTENT_END", "Before", "DRAFT_CONTENT_START", "placeholder_b", "no end here"), md)
	warnings <- character()
	withCallingHandlers(
		clean_markdown(md, clear_draft = TRUE, on_problem = "warn"),
		warning = function(w) {
			warnings <<- c(warnings, conditionMessage(w))
			invokeRestart("muffleWarning")
		}
	)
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

test_that("clear_draft does nothing if no draft markers are present", {
	tmp <- withr::local_tempfile(fileext = ".md")

	original <- c("Just text", "placeholder_total", "Still text")

	writeLines(original, tmp)

	clean_markdown(tmp, clear_draft = TRUE)

	result <- readLines(tmp)

	expect_equal(result, original)
})

# clear_draft
test_that("clear_draft handles inline prefix/suffix with punctuation and preserves surrounding text", {
	tmp <- withr::local_tempfile(fileext = ".md")

	writeLines(
		c(
			"Some more text with scalar added DRAFT_CONTENT_START",
			"placeholder_total",
			"42",
			"DRAFT_CONTENT_END. And another inline but this time as an expression DRAFT_CONTENT_START",
			"placeholder_dfmax",
			"`r { max(df$c1) }`",
			"DRAFT_CONTENT_END.",
			"Tail"
		),
		tmp
	)

	clean_markdown(tmp, clear_draft = TRUE)

	result <- readLines(tmp)

	expect_equal(
		result,
		c(
			"Some more text with scalar added placeholder_total. And another inline but this time as an expression placeholder_dfmax.",
			"Tail"
		)
	)
})

test_that("clear_draft supports custom placeholder_prefix", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines(c("Top", "DRAFT_CONTENT_START", "knit_plot", "99", "DRAFT_CONTENT_END", "Bottom"), tmp)

	expect_equal(clean_markdown(tmp, clear_draft = TRUE, placeholder_prefix = "knit_"), c("Top", "knit_plot", "Bottom"))
})

test_that("clear_draft removes chunk bodies and keeps only the placeholder", {
	tmp <- withr::local_tempfile(fileext = ".md")

	writeLines(
		c(
			"Intro",
			"DRAFT_CONTENT_START",
			"placeholder_mtcarsplot",
			"```{r mtcarsplot, echo=FALSE, warning=FALSE, message=FALSE, fig.width=7}",
			"{",
			"  plot(mtcars$wt, mtcars$mpg)",
			"}",
			"```",
			"DRAFT_CONTENT_END",
			"Outro"
		),
		tmp
	)

	clean_markdown(tmp, clear_draft = TRUE)

	result <- readLines(tmp)

	expect_equal(result, c("Intro", "placeholder_mtcarsplot", "Outro"))
})

test_that("placeholder_markers removes brackets and custom-style blocks", {
	# Sample markdown including multiple markers
	input <- c(
		"Some text [placeholder_a]{custom-style=\"PlaceholderMarker\"} more text",
		"Two markers: [placeholder_1]{custom-style=\"One\"} and [placeholder_2]{custom-style=\"Two\"}.",
		"Unaffected line without markers."
	)

	# Expected output
	expected <- c(
		"Some text placeholder_a more text",
		"Two markers: placeholder_1 and placeholder_2.",
		"Unaffected line without markers."
	)

	# Write temporary file
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines(input, tf)

	# Run cleaner
	clean_markdown(markdown_file = tf, clear_placeholder_styling = TRUE)

	# Read back output
	result <- readLines(tf, warn = FALSE)

	expect_identical(result, expected)
})

test_that("placeholder_markers supports custom placeholder_prefix", {
	input <- c(
		"Some text [knit_plot]{custom-style=\"PlaceholderMarker\"} more text",
		"Not ours: [placeholder_plot]{custom-style=\"PlaceholderMarker\"}."
	)
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines(input, tf)

	result <- clean_markdown(markdown_file = tf, clear_placeholder_styling = TRUE, placeholder_prefix = "knit_")

	expect_identical(result, c("Some text knit_plot more text", input[2]))
})

test_that("clear_placeholder_styling leaves whitespace alone", {
	input <- c(
		"- item",
		"    - nested item",
		"Line with a hard break  ",
		"```{r}",
		"x  <-   1",
		"```",
		"+-----+-----+",
		"| a   | b   |",
		"+-----+-----+",
		"Text [placeholder_a]{custom-style=\"PlaceholderMarker\"} more"
	)
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines(input, tf)

	result <- clean_markdown(tf, clear_placeholder_styling = TRUE)

	expect_identical(result[1:9], input[1:9])
	expect_identical(result[10], "Text placeholder_a more")
})

test_that("clear_placeholder_styling keeps custom styles that are not on placeholders", {
	input <- c(
		"[Note to readers]{custom-style=\"Callout\"}",
		"See [placeholder_a]{custom-style=\"PlaceholderMarker\"} and [Key point]{custom-style=\"Emphasis\"}."
	)
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines(input, tf)

	result <- clean_markdown(tf, clear_placeholder_styling = TRUE)

	expect_identical(result[1], input[1])
	expect_identical(result[2], "See placeholder_a and [Key point]{custom-style=\"Emphasis\"}.")
})

test_that("clear_placeholder_styling does not unwrap a link whose text is a placeholder", {
	input <- "[placeholder_a](https://example.com)"
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines(input, tf)

	expect_identical(clean_markdown(tf, clear_placeholder_styling = TRUE), input)
})

# Combined behaviour ----
test_that("all cleaning steps interact predictably including clear_draft and placeholder_markers", {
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

	# Headings:
	expect_equal(out[1], "## Section title") # heading_offset
	expect_equal(out[2], "") # preserved
	expect_equal(out[3], "") # preserved
	expect_equal(out[4], "### A normal heading") # pptx offset + global offset

	# Citation cleaned:
	expect_equal(out[5], "Some text[@cite].")

	# Draft block collapsed, placeholder extracted AND marker formatting stripped
	expect_equal(out[7], "Inline example placeholder_value and more text.")
})

# Headings inside code ----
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

	out <- clean_markdown(tf, heading_offset = TRUE)

	expected <- input
	expected[5] <- "## Heading"
	expect_identical(out, expected)
})

test_that("pptx_section_offset ignores # lines inside code", {
	input <- c("# Slide", "Body text", "```{r}", "# comment", "x <- 1", "```")
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines(input, tf)

	out <- clean_markdown(tf, pptx_section_offset = TRUE)

	expect_identical(out[1], "## Slide")
	expect_identical(out[4], "# comment")
})

# Word formatting on placeholders ----
test_that("clean() removes superscript and subscript formatting tight around a placeholder", {
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines(c("^placeholder_plot^", "H~placeholder_sub~O"), tf)
	out <- clean_markdown(tf, clear_placeholder_styling = TRUE)
	expect_identical(out, c("placeholder_plot", "Hplaceholder_subO"))
})

test_that("clean() removes bold and italic formatting wrapped round a styled placeholder", {
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines(
		c(
			'**[placeholder_plot]{custom-style="PlaceholderMarker"}**',
			'*[placeholder_tab]{custom-style="PlaceholderMarker"}*'
		),
		tf
	)
	out <- clean_markdown(tf, clear_placeholder_styling = TRUE)
	expect_identical(out, c("placeholder_plot", "placeholder_tab"))
})

test_that("clean() leaves formatting that is not tight against a placeholder", {
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines(c("Some ^superscript^ text and **bold** words", "x^2^ then placeholder_a"), tf)
	out <- clean_markdown(tf, clear_placeholder_styling = TRUE)
	expect_identical(out, c("Some ^superscript^ text and **bold** words", "x^2^ then placeholder_a"))
})

test_that("formatting removal only applies when clear_placeholder_styling is TRUE", {
	tf <- withr::local_tempfile(fileext = ".md")
	writeLines("^placeholder_plot^", tf)
	out <- clean_markdown(tf, clear_placeholder_styling = FALSE)
	expect_identical(out, "^placeholder_plot^")
})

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

test_that("clean_markdown() needs markdown_file", {
	expect_error(clean_markdown(), "markdown_file")
})

test_that("clean_markdown() keeps blank lines at the end of the file", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines(c("DRAFT_CONTENT_START", "placeholder_a", "1", "DRAFT_CONTENT_END", "", ""), tmp)
	expect_identical(clean_markdown(tmp, clear_draft = TRUE, criticmarkup = "accept"), c("placeholder_a", "", ""))
})
