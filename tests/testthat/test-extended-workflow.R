# vignette("extended-workflow") isn't run when it's built (eval = FALSE), so its example is run here. Its files and
# content come from helper-example.R, which the vignette shows.

test_that("the extended-workflow vignette's steps run and give the Markdown it shows", {
	skip_if_no_pandoc()
	dir <- withr::local_tempdir()
	create_base_files(dir, pandoc_run = pandoc_run_test)
	md <- file.path(dir, "example.md")

	convert_markdown(file.path(dir, "example.docx"), markdown_file = md, media_base_dir = file.path(dir, "workflow"))
	expect_length(list.files(file.path(dir, "workflow", "media"), recursive = TRUE), 1L)

	clean_markdown(md, placeholder_prefix = "placeholder_", heading_offset = TRUE, clean_citations = TRUE)
	cleaned <- readLines(md)
	expect_true("## Introduction" %in% cleaned)
	expect_true(any(grepl("[@roseRosesStrategyPreventive2008]", cleaned, fixed = TRUE)))

	suppressMessages(replace_placeholders(
		markdown_file = md,
		placeholder_prefix = "placeholder_",
		validation_path = file.path(dir, "validation"),
		code_content = example_content(),
		draft_mode = FALSE
	))
	filled <- readLines(md)
	# The end of the Markdown, as the vignette shows it
	expect_true("{{< include child_example.qmd >}}" %in% filled)
	expect_true("```{r 1x1plot, echo=FALSE, warning=FALSE, message=FALSE, fig.width=7}" %in% filled)
	expect_true("The number of rows in the data set is `r { nrow(mtcars) }`." %in% filled)
	expect_match(paste(filled, collapse = " "), "adipiscing elit. 42.", fixed = TRUE)
	expect_false(any(grepl("placeholder_", filled, fixed = TRUE)))
	expect_true(file.exists(file.path(dir, "validation", "report.csv")))

	pages <- split_markdown(md, output_dir = file.path(dir, "report"), split_pattern = "^## ", qmd = "separate")
	expect_true(file.exists(file.path(dir, "report", "index.qmd")))
	expect_true(file.exists(file.path(dir, "report", "main-content", "index.qmd")))
	# The include is rewritten so it still finds the child file from the page's folder
	main <- readLines(file.path(dir, "report", "main-content", "output.md"))
	expect_true("{{< include ../../child_example.qmd >}}" %in% main)
})

test_that("the extended-workflow example comes through a round of run_workflow() with every stage ok", {
	skip_if_no_pandoc()
	dir <- withr::local_tempdir()
	withr::local_dir(dir)
	create_base_files(".", pandoc_run = pandoc_run_test)

	suppressMessages(run_workflow(
		input_file = "example.docx",
		markdown_file = "example.md",
		heading_offset = TRUE,
		clean_citations = TRUE,
		code_content = example_content(),
		round_name = "example_r1"
	))
	report <- utils::read.csv(file.path("_rounds", "example_r1", "report.csv"), stringsAsFactors = FALSE)
	expect_setequal(unique(report$id), c("total", "childqmd", "1x1plot", "mtcarsrows"))
	checked <- report[report$stage %in% c("code", "returned", "cleaned", "filled"), ]
	expect_true(all(checked$status == "ok"), label = paste(checked$notes[checked$status != "ok"], collapse = " | "))
})
