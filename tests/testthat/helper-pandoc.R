# Tests that need a real Pandoc use the one knittogether itself would use, found by .resolve_pandoc(). So they run
# wherever convert_markdown() works, including with only the Pandoc that comes with RStudio, Positron or Quarto.

# The Pandoc program and its version, or skip the test if there is none
test_pandoc <- function() {
	resolved <- .resolve_pandoc("default")
	bin <- resolved$binary %||% tryCatch(suppressWarnings(pandoc::pandoc_bin()), error = function(e) "")
	if (!length(bin) || !nzchar(bin) || !file.exists(bin)) {
		testthat::skip("Pandoc not available")
	}
	list(bin = bin, ver = resolved$ver)
}

pandoc_bin <- function() test_pandoc()$bin

skip_if_no_pandoc <- function() invisible(test_pandoc())

skip_if_pandoc_too_old <- function() {
	testthat::skip_if(
		test_pandoc()$ver < .pandoc_min_version(),
		"Pandoc < 3.8.3 does not support reliable PPTX conversion"
	)
}

# Run Pandoc to make a test file. Arguments are passed as written, so quote paths with shQuote().
run_pandoc <- function(args) {
	status <- system2(pandoc_bin(), args)
	if (!identical(status, 0L)) {
		stop("Pandoc failed: ", paste(args, collapse = " "))
	}
	invisible(status)
}

# Write a Word or PowerPoint file from Markdown, standing in for the writer's document. `md` is Markdown text (a
# character vector of lines) or the path to a .md file; the format comes from the extension of `target`.
md_to_office <- function(md, target, args = character()) {
	if (length(md) != 1L || !file.exists(md)) {
		file <- tempfile(fileext = ".md")
		writeLines(md, file)
		md <- file
	}
	run_pandoc(c(shQuote(md), "-f", "markdown", args, "-o", shQuote(target)))
	invisible(target)
}

# Pandoc called the way pandoc::pandoc_run() is, for create_base_files()
pandoc_run_test <- function(args) run_pandoc(shQuote(args))
