# End to end: a Word report becomes a multi-page Quarto website. Needs Pandoc to make the Word file and Quarto to
# render the site, so it is slow and skipped on CRAN.
test_that("a Word report is filled, split and rendered as a multi-page website", {
	skip_on_cran()
	skip_if_no_pandoc()
	skip_if_not_installed("quarto")
	# The Quarto run_workflow(render =) would use, including one that comes with RStudio or Positron
	skip_if(is.null(.quarto_bin()), "Quarto not installed")
	.local_quarto_path()

	site <- withr::local_tempdir()
	withr::local_dir(site)

	# The writer's report: three chapters, a footnote and an image on the second, and a link from the third back to a
	# heading on the second
	grDevices::png("plot.png", width = 60, height = 40)
	graphics::par(mar = rep(0, 4))
	graphics::plot.new()
	grDevices::dev.off()
	writeLines(
		c(
			"# Summary",
			"",
			"In total, placeholder_total people were referred.",
			"",
			"# Local picture",
			"",
			"Rates rose.[^1]",
			"",
			"![A plot](plot.png)",
			"",
			"## Details heading",
			"",
			"More detail.",
			"",
			"# Recommendations",
			"",
			"Act on [the details](#details-heading).",
			"",
			"[^1]: Footnote on page two."
		),
		"draft.md"
	)
	run_pandoc(c("draft.md", "-o", "draft.docx"))
	unlink(c("draft.md", "plot.png"))

	# Fill it, then split it into the site. The source is named with a leading underscore so Quarto doesn't render it
	# as a page of its own.
	suppressMessages(run_workflow(
		input_file = "draft.docx",
		markdown_file = "_report.md",
		media_base_dir = ".",
		code_content = list(total = "42")
	))
	writeLines("referred <- 42", "setup.R")
	split_markdown("_report.md", output_dir = "report", qmd = "separate", setup = "setup.R")
	writeLines(
		c("project:", "  type: website", "website:", "  title: Test", "  sidebar:", "    contents: report"),
		"_quarto.yml"
	)

	quarto::quarto_render(site, quiet = TRUE, as_job = FALSE)

	html <- function(...) paste(readLines(file.path("_site", "report", ..., "index.html"), warn = FALSE), collapse = "\n")
	summary_page <- html()
	local_page <- html("local-picture")
	recs_page <- html("recommendations")

	# The placeholder was filled on the landing page
	expect_match(summary_page, "42", fixed = TRUE)
	# The footnote is on the page that refers to it, and only there
	expect_match(local_page, "Footnote on page two.", fixed = TRUE)
	expect_no_match(summary_page, "Footnote on page two.", fixed = TRUE)
	expect_no_match(recs_page, "Footnote on page two.", fixed = TRUE)
	# The image path resolves from the page's folder
	src <- regmatches(local_page, regexpr("(?<=<img src=\")[^\"]+", local_page, perl = TRUE))
	expect_length(src, 1)
	expect_true(file.exists(file.path("_site", "report", "local-picture", src)))
	# The cross-reference points to the heading on the other page. Quarto may write the path the long way round
	# (`../../report/local-picture/...`), so check where it leads rather than its exact text.
	href <- regmatches(recs_page, regexpr("(?<=href=\")[^\"]*#details-heading(?=\")", recs_page, perl = TRUE))
	expect_length(href, 1)
	target <- file.path("_site", "report", "recommendations", sub("#.*$", "", href))
	expect_identical(
		normalizePath(target, winslash = "/"),
		normalizePath(file.path("_site", "report", "local-picture", "index.html"), winslash = "/")
	)
})
