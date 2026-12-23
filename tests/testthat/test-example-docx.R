# The example document styles its placeholders the ways a writer might: bold, highlighted, a character style, ⟦ ⟧
# brackets and superscript. It also has a filled draft block with bold fences.
test_that("cleaning the example docx leaves bare placeholders and clears its draft block", {
	skip_if_no_pandoc()
	docx <- system.file("extdata", "placeholder_styling_example.docx", package = "knittogether")
	skip_if(!nzchar(docx), "example docx not installed")

	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "example.md")
	convert_markdown(docx, markdown_file = md, media_base_dir = NULL)
	out <- clean_markdown(md, clear_draft = TRUE, placeholder_prefix = "placeholder_")

	expected <- c(
		"- Bold: placeholder_bold",
		"- Highlighted: placeholder_highlight",
		"- A character style of your own: placeholder_styled",
		"- Between brackets: placeholder_bracketed",
		"- Superscript: placeholder_super",
		"placeholder_mtcarsplot"
	)
	expect_true(all(expected %in% out))
	text <- paste(out, collapse = " ")
	expect_match(text, "There are placeholder_total cars", fixed = TRUE)
	expect_no_match(text, "\u27E6|\u27E7|\\*\\*placeholder|\\^placeholder|\\{\\.mark\\}|placeholder_(start|end)_")
})
