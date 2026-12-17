marker <- function(id) sprintf('[placeholder_%s]{custom-style="PlaceholderMarker"}', id)

# Tests for helpers
test_that("markers are hidden, visible or left out, and .wrap_replacement() puts them in place", {
	tmp <- withr::local_tempfile(fileext = ".md")
	fill <- function(mode) {
		writeLines("Total: placeholder_x", tmp)
		replace_placeholders(tmp, code_content = list(x = 1), draft_mode = FALSE, marker_mode = mode)
	}
	expect_identical(fill("hidden"), 'Total: 1 [placeholder_x]{custom-style="PlaceholderMarker"}')
	expect_identical(fill("show"), 'Total: 1 [placeholder_x]{custom-style="PlaceholderMarkerVisible"}')
	expect_identical(fill("off"), "Total: 1")

	hidden <- '[placeholder_x]{custom-style="HiddenStyle"}'
	expect_identical(.wrap_replacement("value", hidden, "inline"), 'value [placeholder_x]{custom-style="HiddenStyle"}')
	expect_identical(.wrap_replacement("value", hidden, "asis"), 'value [placeholder_x]{custom-style="HiddenStyle"}')
	expect_identical(.wrap_replacement("value", hidden, "chunk"), 'value\n[placeholder_x]{custom-style="HiddenStyle"}')
	expect_identical(.wrap_replacement("value", "", "inline"), "value")

	draft <- c("START", "END")
	expect_identical(
		.wrap_replacement("value", hidden, "inline", draft),
		'START [placeholder_x]{custom-style="HiddenStyle"} value END'
	)
	# Asis text gets lines of its own when its placeholder was alone on its line, and stays on one line when it shares
	# the line with other text, as in a heading or table cell
	expect_identical(
		.wrap_replacement("value", hidden, "asis", draft),
		'START\n[placeholder_x]{custom-style="HiddenStyle"}\nvalue\nEND'
	)
	expect_identical(
		.wrap_replacement("value", hidden, "asis", draft, alone = FALSE),
		'START [placeholder_x]{custom-style="HiddenStyle"} value END'
	)
	expect_identical(.wrap_replacement("value", "", "chunk", draft), "START\nvalue\nEND")
})

# placeholder_map() ----

test_that("placeholder_map() combines specs and scalars under their IDs", {
	spec1 <- define_content("slug1", "inline", content = 1)
	spec2 <- define_content("slug2", "asis", content = "abc")
	expect_identical(
		placeholder_map(specs = list(spec1, spec2), scalars = list(total = 42)),
		list(slug1 = spec1, slug2 = spec2, total = 42)
	)
})

test_that("placeholder_map() rejects repeated, clashing, unnamed and unusable IDs", {
	s1 <- define_content("dup", "inline", content = 1)
	s2 <- define_content("dup", "chunk", content = 2)
	expect_error(placeholder_map(specs = list(s1, s2)), "more than once", class = "knittogether_error")
	expect_error(placeholder_map(specs = list(s1), scalars = list(dup = 99)), "both", class = "knittogether_error")
	expect_error(placeholder_map(scalars = list(1, 2)), class = "knittogether_error")
	expect_error(placeholder_map(scalars = list(a = 1, 2)), class = "knittogether_error")
	expect_error(placeholder_map(scalars = list("my total" = 1)), class = "knittogether_error")
	expect_error(placeholder_map(scalars = list("a-b" = 1)), "a-b", class = "knittogether_error")
})

# replace_placeholders() ----

test_that("replace_placeholders() fills scalars and each kind of content", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines(
		c(
			"Value: placeholder_total",
			"Inline: placeholder_inline",
			"Chunk:",
			"",
			"placeholder_plot",
			"",
			"Asis: placeholder_raw"
		),
		tmp
	)
	map <- placeholder_map(
		specs = list(
			define_content("inline", "inline", mean(1:3), description = "inline test"),
			define_content("plot", "chunk", plot(1:3), chunk_options = list(echo = FALSE)),
			define_content("raw", "asis", "{{< include file.qmd >}}")
		),
		scalars = list(total = 42)
	)

	out <- replace_placeholders(tmp, code_content = map, draft_mode = FALSE, marker_mode = "off")
	expect_identical(
		out,
		c(
			"Value: 42",
			"Inline: `r mean(1:3)`",
			"Chunk:",
			"",
			"```{r plot, echo=FALSE}",
			"plot(1:3)",
			"```",
			"",
			"Asis: {{< include file.qmd >}}"
		)
	)
})

test_that("in draft mode, each kind of content is laid out so the line it sits on still works", {
	tmp <- withr::local_tempfile(fileext = ".md")
	input <- c(
		"# Total: placeholder_total",
		"",
		"| a | b |",
		"|---|---|",
		"| x | placeholder_bold |",
		"| y | placeholder_total |",
		"",
		"placeholder_include",
		"",
		"placeholder_plot"
	)
	writeLines(input, tmp)
	map <- placeholder_map(
		specs = list(
			define_content("bold", "asis", "**bold**"),
			define_content("include", "asis", "{{< include file.qmd >}}"),
			define_content("plot", "chunk", plot(1))
		),
		scalars = list(total = 42)
	)
	out <- replace_placeholders(tmp, code_content = map)
	expect_identical(
		out,
		c(
			paste("# Total: DRAFT_CONTENT_START", marker("total"), "42 DRAFT_CONTENT_END"),
			"",
			"| a | b |",
			"|---|---|",
			paste("| x | DRAFT_CONTENT_START", marker("bold"), "**bold** DRAFT_CONTENT_END |"),
			paste("| y | DRAFT_CONTENT_START", marker("total"), "42 DRAFT_CONTENT_END |"),
			"",
			"DRAFT_CONTENT_START",
			marker("include"),
			"{{< include file.qmd >}}",
			"DRAFT_CONTENT_END",
			"",
			"DRAFT_CONTENT_START",
			marker("plot"),
			"```{r plot}",
			"plot(1)",
			"```",
			"DRAFT_CONTENT_END"
		)
	)

	# clear_draft turns every block back into its placeholder
	expect_identical(clean_markdown(tmp, clear_draft = TRUE), input)
})

test_that("a placeholder only matches as a whole word, whatever the order of code_content", {
	tmp <- withr::local_tempfile(fileext = ".md")
	input <- c("placeholder_a placeholder_a_b placeholder_a_b_c", "my_placeholder_a and placeholder_a.")
	fill <- function(content, draft = FALSE) {
		writeLines(input, tmp)
		replace_placeholders(tmp, code_content = content, draft_mode = draft, marker_mode = if (draft) "hidden" else "off")
	}

	expected <- c("1 2 3", "my_placeholder_a and 1.")
	expect_identical(fill(list(a = "1", a_b = "2", a_b_c = "3")), expected)
	expect_identical(fill(list(a_b_c = "3", a = "1", a_b = "2")), expected)

	# In draft mode the markers hold the placeholder too, and a shorter one must not match inside them
	block <- function(id, value) paste("DRAFT_CONTENT_START", marker(id), value, "DRAFT_CONTENT_END")
	expect_identical(
		fill(list(a = "1", a_b = "2", a_b_c = "3"), draft = TRUE),
		c(
			paste(block("a", "1"), block("a_b", "2"), block("a_b_c", "3")),
			paste0("my_placeholder_a and ", block("a", "1"), ".")
		)
	)
})

test_that("replace_placeholders() inserts backslashes in content literally", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines("placeholder_path", tmp)
	out <- replace_placeholders(tmp, code_content = list(path = "C:\\data\\1"), draft_mode = FALSE, marker_mode = "off")
	expect_identical(out, "C:\\data\\1")
})

test_that("a chunk keeps its plain label, and copies used again get distinct labels", {
	tmp <- withr::local_tempfile(fileext = ".md")
	spec <- define_content("plot", "chunk", plot(1:3))
	fill <- function(input) {
		writeLines(input, tmp)
		replace_placeholders(tmp, code_content = list(plot = spec), draft_mode = FALSE, marker_mode = "off")
	}

	expect_identical(
		fill(c("first", "", "placeholder_plot", "", "second", "", "placeholder_plot")),
		c("first", "", "```{r plot}", "plot(1:3)", "```", "", "second", "", "```{r plot_2}", "plot(1:3)", "```")
	)
	expect_identical(fill(c("only", "", "placeholder_plot")), c("only", "", "```{r plot}", "plot(1:3)", "```"))
})

test_that("as_child writes the chunk to a child file and includes it, and respects overwrite = FALSE", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	out <- file.path(tmp, "out.md")
	child <- file.path(tmp, "kids", "child_kid.qmd")
	writeLines(c("placeholder_kid", "", "placeholder_kid"), md)
	spec <- define_content(
		"kid",
		"chunk",
		plot(1),
		chunk_options = list(echo = FALSE, as_child = TRUE, child_dir = "kids")
	)
	fill <- function(overwrite = TRUE) {
		replace_placeholders(
			md,
			code_content = placeholder_map(specs = list(spec)),
			output_file = out,
			draft_mode = FALSE,
			marker_mode = "off",
			overwrite = overwrite
		)
	}

	# Every copy includes the one child file, which holds the chunk without the knittogether-only options
	expect_identical(fill(), c("{{< include kids/child_kid.qmd >}}", "", "{{< include kids/child_kid.qmd >}}"))
	expect_identical(readLines(child), c("```{r kid, echo=FALSE}", "plot(1)", "```"))

	# An existing child file is an error, and is left alone
	unlink(out)
	writeLines("existing", child)
	expect_error(fill(overwrite = FALSE), class = "knittogether_error")
	expect_identical(readLines(child), "existing")

	# An existing output file stops the run before any child file is written
	unlink(child)
	writeLines("existing", out)
	expect_error(fill(overwrite = FALSE), class = "knittogether_error")
	expect_false(file.exists(child))
})

test_that("as_child, child_dir and engine are not written as chunk options", {
	opts <- list(engine = "r", echo = FALSE, as_child = TRUE, child_dir = "kids")
	chunk <- .format_chunk_expr(quote(1 + 1), "slug1", opts)
	expect_identical(chunk, "```{r slug1, echo=FALSE}\n1 + 1\n```")
})

# define_content() ----

test_that("define_content() captures content injected with !! (for use in functions and lapply)", {
	exprs <- list(quote(mean(1:3)), quote(sum(1:3)))
	specs <- lapply(seq_along(exprs), function(i) {
		define_content(placeholder_id = paste0("s", i), output_mode = "inline", content = !!exprs[[i]])
	})
	expect_identical(specs[[1]]$content_expr, quote(mean(1:3)))
	expect_identical(specs[[2]]$content_expr, quote(sum(1:3)))
})

test_that("a top-level { } block is unwrapped so each statement is its own line in a chunk", {
	spec <- define_content(placeholder_id = "two", output_mode = "chunk", content = {
		a <- 1
		a + 1
	})
	expect_identical(.format_chunk_expr(spec$content_expr, "two", list()), "```{r two}\na <- 1\na + 1\n```")
})

test_that("expressions that are not a { } block are written unchanged in a chunk", {
	expect_identical(.format_chunk_expr(quote(mean(1:3)), "m", list()), "```{r m}\nmean(1:3)\n```")
})

test_that("define_content() rejects placeholder IDs that could never match", {
	expect_error(define_content(placeholder_id = "my-plot", content = 1), class = "knittogether_error")
	expect_error(define_content(placeholder_id = "my plot", content = 1), class = "knittogether_error")
	expect_error(define_content(placeholder_id = c("a", "b"), content = 1), class = "knittogether_error")
	expect_s3_class(define_content(placeholder_id = "my_plot_2", content = 1), "content_spec")
})

# Chunk options and inline code ----

test_that("chunk options with several values or quotes are written as valid R", {
	options <- list(fig.dim = c(6, 4), fig.cap = 'He said "hi"', echo = FALSE, fig.width = 7)
	header <- strsplit(.format_chunk_expr(quote(plot(1)), "plot", options), "\n")[[1]][1]
	expect_identical(header, '```{r plot, fig.dim=c(6, 4), fig.cap="He said \\"hi\\"", echo=FALSE, fig.width=7}')
	# knitr can read the options back
	opts <- eval(parse(text = paste0("list(", sub("^```\\{r plot, (.*)\\}$", "\\1", header), ")")))
	expect_equal(opts$fig.dim, c(6, 4))
	expect_equal(opts$fig.cap, 'He said "hi"')
})

test_that(".flatten_expr() puts any expression on one line that R can still read", {
	cases <- list(
		quote({
			a <- nrow(mtcars)
			a * 2
		}),
		quote(
			if (nrow(mtcars) > 10) {
				x <- "many"
				toupper(x)
			} else {
				"few"
			}
		),
		quote(sapply(1:3, function(i) {
			j <- i^2
			j + 1
		})),
		quote(mtcars[, 1][1:2]),
		quote(paste("line one\nline two", strrep("x", 600)))
	)
	for (e in cases) {
		one <- .flatten_expr(e)
		expect_false(grepl("\n", one, fixed = TRUE))
		expect_identical(eval(parse(text = one)[[1]]), eval(e))
	}
})

test_that("multi-statement inline content becomes valid one-line inline code", {
	spec <- define_content(placeholder_id = "n", output_mode = "inline", content = {
		a <- nrow(mtcars)
		a * 2
	})
	expect_identical(.flatten_expr(spec$content_expr), "{ a <- nrow(mtcars); a * 2 }")
})

test_that("define_content() rejects inline content that can't be written as one line of R", {
	# An object injected with !! has no R code that makes it, so it deparses to something like <environment>
	expect_error(
		define_content(placeholder_id = "p", output_mode = "inline", content = !!new.env()),
		"one line of R code",
		class = "knittogether_error"
	)
})

test_that("replace_placeholders() errors on content it can't write, and on unnamed code_content", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines("Total: placeholder_total", tmp)
	expect_error(
		replace_placeholders(tmp, code_content = list(total = 1:3)),
		"single value",
		class = "knittogether_error"
	)
	expect_error(replace_placeholders(tmp, code_content = list(1)), "named list", class = "knittogether_error")
})

test_that("define_content() rejects inline content with a backtick", {
	expect_error(
		define_content(placeholder_id = "x", output_mode = "inline", content = mtcars$`mpg`[1] + df$`my col`),
		"backtick",
		class = "knittogether_error"
	)
	# Chunks can contain backticks
	expect_s3_class(define_content(placeholder_id = "x", output_mode = "chunk", content = df$`my col`), "content_spec")
})

# Draft blocks ----

test_that("draft_mode = FALSE strips one-line and multi-line draft blocks left by an earlier pass", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines(c("Total placeholder_total here.", "", "placeholder_plot"), tmp)
	old_spec <- define_content(placeholder_id = "plot", output_mode = "chunk", content = plot(1))
	new_spec <- define_content(placeholder_id = "plot", output_mode = "chunk", content = hist(2))

	replace_placeholders(tmp, code_content = placeholder_map(specs = list(old_spec), scalars = list(total = 5)))
	expect_true(any(grepl("DRAFT_CONTENT_START", readLines(tmp), fixed = TRUE)))

	out <- replace_placeholders(
		tmp,
		code_content = placeholder_map(specs = list(new_spec), scalars = list(total = 6)),
		draft_mode = FALSE,
		marker_mode = "off"
	)
	# The old values are gone, not left beside the new ones
	expect_identical(out, c("Total 6 here.", "", "```{r plot}", "hist(2)", "```"))
})

test_that("a draft block with no placeholder marker is kept, in either draft mode", {
	tmp <- withr::local_tempfile(fileext = ".md")
	block <- c("DRAFT_CONTENT_START", "hand-written text", "DRAFT_CONTENT_END")
	for (draft in c(FALSE, TRUE)) {
		writeLines(c(block, "", "placeholder_total"), tmp)
		out <- replace_placeholders(tmp, code_content = list(total = "7"), draft_mode = draft)
		expect_identical(out[1:3], block)
	}
})

test_that("a chunk placeholder that shares its line warns, naming the line and where it is", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines(
		c(
			"See placeholder_plot below.",
			"",
			"# Heading placeholder_plot",
			"",
			"| a | placeholder_plot |",
			"",
			"placeholder_plot"
		),
		tmp
	)
	spec <- define_content(placeholder_id = "plot", output_mode = "chunk", content = plot(1))

	w <- tryCatch(
		replace_placeholders(
			tmp,
			code_content = placeholder_map(specs = list(spec)),
			output_file = tempfile(fileext = ".md")
		),
		knittogether_chunk_placement = function(w) w
	)
	expect_s3_class(w, "knittogether_chunk_placement")
	msg <- conditionMessage(w)
	expect_match(msg, "line 1 (text)", fixed = TRUE)
	expect_match(msg, "line 3 (heading)", fixed = TRUE)
	expect_match(msg, "line 5 (table)", fixed = TRUE)
	expect_false(grepl("line 7", msg, fixed = TRUE))
})

test_that("a chunk placeholder on its own line doesn't warn", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines(c("Some text.", "", "  placeholder_plot  ", "", "More text."), tmp)
	spec <- define_content(placeholder_id = "plot", output_mode = "chunk", content = plot(1))
	expect_no_warning(replace_placeholders(tmp, code_content = placeholder_map(specs = list(spec))))
})

# Running again ----

test_that("running replace_placeholders() twice in draft mode refreshes the content instead of nesting it", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines(c("Total placeholder_total here.", "", "placeholder_plot", "", "End"), tmp)
	spec <- function(n) define_content(placeholder_id = "plot", output_mode = "chunk", content = plot(!!n))

	first <- replace_placeholders(tmp, code_content = placeholder_map(specs = list(spec(1)), scalars = list(total = 5)))
	second <- replace_placeholders(tmp, code_content = placeholder_map(specs = list(spec(2)), scalars = list(total = 6)))

	expect_identical(
		second,
		c(
			paste("Total DRAFT_CONTENT_START", marker("total"), "6 DRAFT_CONTENT_END here."),
			"",
			"DRAFT_CONTENT_START",
			marker("plot"),
			"```{r plot}",
			"plot(2)",
			"```",
			"DRAFT_CONTENT_END",
			"",
			"End"
		)
	)
})

test_that("draft_mode = TRUE with marker_mode = 'off' warns that the content can't be cleared", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines("Total placeholder_total here.", tmp)
	expect_warning(
		replace_placeholders(tmp, code_content = list(total = 5), marker_mode = "off"),
		class = "knittogether_marker_off"
	)
	writeLines("Total placeholder_total here.", tmp)
	expect_no_warning(replace_placeholders(tmp, code_content = list(total = 5), marker_mode = "off", draft_mode = FALSE))
})

test_that("replace_placeholders() keeps blank lines at the end of the file", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines(c("placeholder_total", "", ""), tmp)
	out <- replace_placeholders(tmp, code_content = list(total = 1), draft_mode = FALSE, marker_mode = "off")
	expect_identical(out, c("1", "", ""))
	expect_identical(readLines(tmp), c("1", "", ""))
})

test_that("replace_placeholders() accepts an empty code_content, and still clears old draft blocks", {
	md <- withr::local_tempfile(fileext = ".md")
	writeLines(paste("Total: DRAFT_CONTENT_START", marker("x"), "32 DRAFT_CONTENT_END."), md)
	expect_no_error(replace_placeholders(md))
	expect_identical(readLines(md), "Total: placeholder_x.")
	expect_no_error(replace_placeholders(md, code_content = placeholder_map()))
})

test_that("a broken draft block warns, naming its line, and is left alone while the rest is filled", {
	md <- withr::local_tempfile(fileext = ".md")
	broken <- c("DRAFT_CONTENT_START", marker("x"), "old")
	writeLines(c("Total: placeholder_x", "", broken), md)
	expect_warning(
		out <- replace_placeholders(md, code_content = list(x = 1)),
		"line 3.*has no DRAFT_CONTENT_END",
		class = "knittogether_broken_block"
	)
	expect_identical(out, c(paste("Total: DRAFT_CONTENT_START", marker("x"), "1 DRAFT_CONTENT_END"), "", broken))

	# An intact file gives no warning
	writeLines("Total: placeholder_x", md)
	expect_no_warning(replace_placeholders(md, code_content = list(x = 1)))
})
