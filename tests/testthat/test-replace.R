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
	expect_identical(
		.wrap_replacement("value", hidden, "asis", draft),
		'START\n[placeholder_x]{custom-style="HiddenStyle"}\nvalue\nEND'
	)
	expect_identical(.wrap_replacement("value", "", "chunk", draft), "START\nvalue\nEND")
})

test_that(".write_child_qmd() writes a child chunk next to the parent and returns its relative path", {
	tmp_dir <- withr::local_tempdir()
	parent <- file.path(tmp_dir, "doc.md")
	writeLines("x", parent)

	result <- .write_child_qmd(parent, "plot", quote(plot(1)), chunk_options = list(echo = FALSE, as_child = TRUE))

	expect_identical(result, "child_plot.qmd")
	child <- readLines(file.path(tmp_dir, result))
	# Same header as an inline chunk
	expect_identical(child, c("```{r plot, echo=FALSE}", "plot(1)", "```"))
})

# Tests for define_content()
test_that("define_content creates a valid content_spec with correct fields", {
	spec <- define_content(
		description = "Test plot",
		placeholder_id = "plot1",
		output_mode = "chunk",
		content = {
			plot(1:10)
		},
		chunk_options = list(echo = FALSE, fig.width = 6)
	)

	expect_s3_class(spec, "content_spec")
	expect_equal(spec$description, "Test plot")
	expect_equal(spec$placeholder_id, "plot1")
	expect_equal(spec$output_mode, "chunk")

	# content_expr must be an unevaluated expression
	expect_true(is.language(spec$content_expr))

	expect_equal(spec$chunk_options, list(echo = FALSE, fig.width = 6))
})

test_that("define_content rejects invalid output_mode", {
	expect_error(define_content("id", "WRONG", content = 1, description = "desc"), "one of")
})

test_that("define_content stores string literal correctly in asis mode", {
	spec <- define_content(
		description = "literal",
		placeholder_id = "include_qmd",
		output_mode = "asis",
		content = "{{< include file.qmd >}}"
	)

	expect_equal(spec$output_mode, "asis")
	expect_false(is.language(spec$content_expr))
})

# ------------------------------------------------------------
# placeholder_map()
# ------------------------------------------------------------

test_that("placeholder_map builds correct slug → spec mapping", {
	spec1 <- define_content("slug1", "inline", content = 1, description = "A")
	spec2 <- define_content("slug2", "asis", content = "abc", description = "B")

	map <- placeholder_map(specs = list(spec1, spec2))

	expect_equal(names(map), c("slug1", "slug2"))
	expect_s3_class(map$slug1, "content_spec")
	expect_s3_class(map$slug2, "content_spec")
})

test_that("placeholder_map includes scalars and spec slugs without collision", {
	spec <- define_content("slug1", "inline", content = 1, description = "A")

	map <- placeholder_map(specs = list(spec), scalars = list(total = 42))

	expect_equal(names(map), c("slug1", "total"))
	expect_equal(map$total, 42)
})

test_that("placeholder_map errors when specs contain duplicates or scalar collisions", {
	s1 <- define_content("dup", "inline", content = 1, description = "one")
	s2 <- define_content("dup", "chunk", content = 2, description = "two")

	expect_error(placeholder_map(specs = list(s1, s2)), "more than once", class = "knittogether_error")
	expect_error(placeholder_map(specs = list(s1), scalars = list(dup = 99)), "both", class = "knittogether_error")
})

test_that("placeholder_map() errors when any scalar is unnamed", {
	expect_error(placeholder_map(scalars = list(1, 2)), class = "knittogether_error")
	expect_error(placeholder_map(scalars = list(a = 1, 2)), class = "knittogether_error")
})

# ------------------------------------------------------------
# replace_placeholders(): minimal integration behaviour with define_content + placeholder_map
# ------------------------------------------------------------

test_that("replace_placeholders() inserts scalar and content_spec (inline, chunk, asis) correctly", {
	tmp <- tempfile(fileext = ".md")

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

	# specs
	spec_inline <- define_content(
		description = "inline test",
		"inline",
		"inline",
		content = {
			mean(1:3)
		}
	)

	spec_chunk <- define_content(
		description = "chunk test",
		"plot",
		"chunk",
		content = {
			plot(1:3)
		},
		chunk_options = list(echo = FALSE)
	)

	spec_asis <- define_content("raw", "asis", content = "{{< include file.qmd >}}", description = "asis test")

	# build code map
	map <- placeholder_map(specs = list(spec_inline, spec_chunk, spec_asis), scalars = list(total = 42))

	out <- replace_placeholders(tmp, code_content = map, draft_mode = FALSE)

	# scalar
	expect_true(any(grepl("42", out)))

	# inline R: must contain inline `r expression`
	expect_true(any(grepl("`r \\{ mean", out)))

	# chunk header (R by default)
	expect_true(any(grepl("```\\{r plot", out)))

	# literal text from asis
	expect_true(any(grepl("include file.qmd", out)))
})

test_that("replace_placeholders() does not let one placeholder match inside a longer one", {
	tmp <- tempfile(fileext = ".md")

	for (draft in c(FALSE, TRUE)) {
		writeLines(c("A: placeholder_plot", "B: placeholder_plot_2"), tmp)
		out <- replace_placeholders(tmp, code_content = list(plot = "ONE", plot_2 = "TWO"), draft_mode = draft)
		txt <- paste(out, collapse = "\n")

		expect_equal(lengths(regmatches(txt, gregexpr("ONE", txt))), 1L)
		expect_equal(lengths(regmatches(txt, gregexpr("TWO", txt))), 1L)
		expect_match(txt, "[placeholder_plot]{custom-style=\"PlaceholderMarker\"}", fixed = TRUE)
		expect_match(txt, "[placeholder_plot_2]{custom-style=\"PlaceholderMarker\"}", fixed = TRUE)
		expect_no_match(txt, "}_2", fixed = TRUE)
	}
})

test_that("replace_placeholders() result does not depend on the order of code_content", {
	tmp <- tempfile(fileext = ".md")
	lines <- c("placeholder_a placeholder_a_b placeholder_a_b_c")

	writeLines(lines, tmp)
	out1 <- replace_placeholders(
		tmp,
		code_content = list(a = "1", a_b = "2", a_b_c = "3"),
		draft_mode = FALSE,
		marker_mode = "off"
	)
	writeLines(lines, tmp)
	out2 <- replace_placeholders(
		tmp,
		code_content = list(a_b_c = "3", a = "1", a_b = "2"),
		draft_mode = FALSE,
		marker_mode = "off"
	)

	expect_identical(out1, "1 2 3")
	expect_identical(out2, "1 2 3")
})

test_that("replace_placeholders() ignores tokens embedded in longer identifiers", {
	tmp <- tempfile(fileext = ".md")
	writeLines("my_placeholder_x and placeholder_x", tmp)
	out <- replace_placeholders(tmp, code_content = list(x = "X"), draft_mode = FALSE, marker_mode = "off")
	expect_identical(out, "my_placeholder_x and X")
})

test_that("replace_placeholders() inserts backslashes in content literally", {
	tmp <- tempfile(fileext = ".md")
	writeLines("placeholder_path", tmp)
	out <- replace_placeholders(tmp, code_content = list(path = "C:\\data\\1"), draft_mode = FALSE, marker_mode = "off")
	expect_identical(out, "C:\\data\\1")
})

test_that("a chunk keeps its plain label, and copies used again get distinct labels", {
	tmp <- tempfile(fileext = ".md")
	writeLines(c("first", "", "placeholder_plot", "", "second", "", "placeholder_plot"), tmp)
	spec <- define_content(
		description = "plot",
		"plot",
		"chunk",
		content = {
			plot(1:3)
		}
	)

	out <- replace_placeholders(tmp, code_content = list(plot = spec), draft_mode = FALSE, marker_mode = "off")
	txt <- paste(out, collapse = "\n")

	expect_match(txt, "```{r plot}", fixed = TRUE)
	expect_match(txt, "```{r plot_2}", fixed = TRUE)
	labels <- regmatches(txt, gregexpr("```\\{r [A-Za-z0-9_]+", txt))[[1]]
	expect_false(anyDuplicated(labels) > 0)

	writeLines(c("only", "", "placeholder_plot"), tmp)
	once <- replace_placeholders(tmp, code_content = list(plot = spec), draft_mode = FALSE, marker_mode = "off")
	expect_true(any(grepl("```{r plot}", once, fixed = TRUE)))
	expect_false(any(grepl("plot_2", once, fixed = TRUE)))
})

test_that("as_child, child_dir and engine are not written as chunk options", {
	opts <- list(engine = "r", echo = FALSE, as_child = TRUE, child_dir = "kids")
	chunk <- .format_chunk_expr(quote(1 + 1), "slug1", opts)
	expect_identical(chunk, "```{r slug1, echo=FALSE}\n1 + 1\n```")
})

# define_content() usability (NEW) ----
test_that("define_content() works without a description", {
	spec <- define_content(placeholder_id = "p", output_mode = "inline", content = mean(1:3))
	expect_null(spec$description)
	expect_identical(spec$content_expr, quote(mean(1:3)))
})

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
	chunk <- .format_chunk_expr(spec$content_expr, "two", list())
	lines <- strsplit(chunk, "\n", fixed = TRUE)[[1]]
	expect_identical(lines[1], "```{r two}")
	expect_identical(lines[2:3], c("a <- 1", "a + 1"))
	expect_identical(lines[4], "```")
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

test_that("as_child respects overwrite = FALSE", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	writeLines("placeholder_kid", md)
	spec <- define_content(
		placeholder_id = "kid",
		output_mode = "chunk",
		content = plot(1),
		chunk_options = list(as_child = TRUE)
	)
	writeLines("existing", file.path(tmp, "child_kid.qmd"))

	expect_error(
		replace_placeholders(
			md,
			code_content = placeholder_map(specs = list(spec)),
			output_file = file.path(tmp, "out.md"),
			overwrite = FALSE
		),
		class = "knittogether_error"
	)
	expect_equal(readLines(file.path(tmp, "child_kid.qmd")), "existing")
})

test_that("with overwrite = FALSE, an existing output file stops the run before child files are written", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "doc.md")
	out <- file.path(tmp, "out.md")
	writeLines("placeholder_kid", md)
	writeLines("existing", out)
	spec <- define_content(
		placeholder_id = "kid",
		output_mode = "chunk",
		content = plot(1),
		chunk_options = list(as_child = TRUE)
	)

	expect_error(
		replace_placeholders(md, code_content = placeholder_map(specs = list(spec)), output_file = out, overwrite = FALSE),
		class = "knittogether_error"
	)
	expect_false(file.exists(file.path(tmp, "child_kid.qmd")))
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
	expect_error(replace_placeholders(tmp, code_content = list(total = 1:3)), "single value", class = "knittogether_error")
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

test_that("inline draft blocks are one line, so headings and table cells survive", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines(
		c("# Total: placeholder_total", "", "| Area | Count |", "|---|---|", "| Camden | placeholder_total |"),
		tmp
	)

	out <- replace_placeholders(tmp, code_content = placeholder_map(scalars = list(total = 5)))
	expect_length(out, 5)
	expect_identical(
		out[1],
		'# Total: DRAFT_CONTENT_START [placeholder_total]{custom-style="PlaceholderMarker"} 5 DRAFT_CONTENT_END'
	)
	expect_identical(
		out[5],
		'| Camden | DRAFT_CONTENT_START [placeholder_total]{custom-style="PlaceholderMarker"} 5 DRAFT_CONTENT_END |'
	)

	# clear_draft turns them back into placeholders
	expect_identical(
		clean_markdown(tmp, clear_draft = TRUE)[c(1, 5)],
		c("# Total: placeholder_total", "| Camden | placeholder_total |")
	)
})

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
		marker_mode = "hidden"
	)
	txt <- paste(out, collapse = "\n")
	expect_false(grepl("DRAFT_CONTENT", txt, fixed = TRUE))
	expect_match(txt, "Total 6 [placeholder_total]", fixed = TRUE)
	expect_match(txt, "```{r plot}\nhist(2)", fixed = TRUE)
	# The old values are gone, not left beside the new ones
	expect_false(grepl("5", txt, fixed = TRUE))
	expect_false(grepl("plot(1)", txt, fixed = TRUE))
})

test_that("draft_mode = FALSE leaves draft blocks without a placeholder marker unchanged", {
	tmp <- withr::local_tempfile(fileext = ".md")
	writeLines(c("DRAFT_CONTENT_START", "hand-written text", "DRAFT_CONTENT_END", "", "placeholder_total"), tmp)

	out <- replace_placeholders(tmp, code_content = list(total = "7"), draft_mode = FALSE, marker_mode = "off")
	expect_identical(out, c("DRAFT_CONTENT_START", "hand-written text", "DRAFT_CONTENT_END", "", "7"))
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

	txt <- paste(second, collapse = "\n")
	expect_equal(lengths(regmatches(txt, gregexpr("DRAFT_CONTENT_START", txt, fixed = TRUE))), 2L)
	expect_identical(second[1], gsub("5", "6", first[1], fixed = TRUE))
	expect_match(txt, "plot(2)", fixed = TRUE)
	expect_false(grepl("plot(1)", txt, fixed = TRUE))
	expect_identical(second[length(second)], "End")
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
	writeLines(
		"Total: DRAFT_CONTENT_START [placeholder_x]{custom-style=\"PlaceholderMarker\"} 32 DRAFT_CONTENT_END.",
		md
	)
	expect_no_error(replace_placeholders(md))
	expect_identical(readLines(md), "Total: placeholder_x.")
	expect_no_error(replace_placeholders(md, code_content = placeholder_map()))
})

test_that("replace_placeholders() keeps a draft block with no marker", {
	md <- withr::local_tempfile(fileext = ".md")
	writeLines(c("DRAFT_CONTENT_START", "old output", "DRAFT_CONTENT_END"), md)
	replace_placeholders(md, code_content = list(x = 1))
	expect_identical(readLines(md), c("DRAFT_CONTENT_START", "old output", "DRAFT_CONTENT_END"))
})

test_that("placeholder_map() rejects scalar names that could never be found", {
	expect_error(placeholder_map(scalars = list("my total" = 1)), class = "knittogether_error")
	expect_error(placeholder_map(scalars = list("a-b" = 1)), "a-b")
})

test_that("replace_placeholders() warns about a broken draft block, naming its line, and still fills the file", {
	md <- withr::local_tempfile(fileext = ".md")
	writeLines(c("Intro", "", "DRAFT_CONTENT_START", "[placeholder_x]{custom-style=\"PlaceholderMarker\"}", "old"), md)
	expect_warning(
		replace_placeholders(md, code_content = list(x = 1)),
		"line 3.*has no DRAFT_CONTENT_END",
		class = "knittogether_broken_block"
	)
	expect_true(file.exists(md))
	# An intact file gives no warning
	writeLines("Total: placeholder_x", md)
	expect_no_warning(replace_placeholders(md, code_content = list(x = 1)))
})
