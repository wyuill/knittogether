# Pandoc's docx writer turns spans with these classes into real Word tracked changes and comments, so a test
# document can be made without a binary fixture.
make_tracked_docx <- function(dir) {
	md <- file.path(dir, "tracked.md")
	writeLines(
		c(
			'The rate was [high]{.deletion author="Ann" date="2026-01-01T00:00:00Z"}[very high]{.insertion author="Ann" date="2026-01-01T00:00:00Z"} this year.',
			"",
			'Another [Check this source]{.comment-start id="0" author="Bob" date="2026-01-01T00:00:00Z"}sentence[]{.comment-end id="0"} here.'
		),
		md
	)
	# A space in the name also covers quoting of paths passed to Pandoc
	docx <- file.path(dir, "tracked draft.docx")
	pandoc::pandoc_run(c(shQuote(md), "-o", shQuote(docx)))
	docx
}

test_that("track_changes = 'all' keeps tracked changes and comments as CriticMarkup", {
	skip_if_not(pandoc::pandoc_available())
	tmp <- withr::local_tempdir()
	docx <- make_tracked_docx(tmp)
	out <- file.path(tmp, "out.md")

	convert_markdown(docx, markdown_file = out, media_base_dir = NULL, track_changes = "all")
	txt <- paste(readLines(out), collapse = " ")

	expect_match(txt, "{--high--}{++very high++}", fixed = TRUE)
	expect_match(txt, "{==sentence==}{>>Bob: Check this source<<}", fixed = TRUE)
})

test_that("track_changes = 'accept' and 'reject' apply or undo the changes", {
	skip_if_not(pandoc::pandoc_available())
	tmp <- withr::local_tempdir()
	docx <- make_tracked_docx(tmp)

	accepted <- file.path(tmp, "accepted.md")
	convert_markdown(docx, markdown_file = accepted, media_base_dir = NULL)
	expect_match(paste(readLines(accepted), collapse = " "), "The rate was very high this year.", fixed = TRUE)

	rejected <- file.path(tmp, "rejected.md")
	convert_markdown(docx, markdown_file = rejected, media_base_dir = NULL, track_changes = "reject")
	expect_match(paste(readLines(rejected), collapse = " "), "The rate was high this year.", fixed = TRUE)
})

test_that("clean_markdown(criticmarkup =) accepts or rejects every kind of change", {
	tmp <- withr::local_tempdir()
	md <- file.path(tmp, "cm.md")
	src <- c(
		"Rate {--high--}{++very high++}, {~~old~>new~~} value.",
		"Note {==this==}{>>Bob: check<<} and {>>lone comment<<}end.",
		"A change {++across",
		"two lines++}."
	)

	writeLines(src, md)
	expect_equal(
		clean_markdown(md, criticmarkup = "accept"),
		c("Rate very high, new value.", "Note this and end.", "A change across", "two lines.")
	)

	writeLines(src, md)
	expect_equal(
		clean_markdown(md, criticmarkup = "reject"),
		c("Rate high, old value.", "Note this and end.", "A change .")
	)

	writeLines(src, md)
	expect_equal(clean_markdown(md), src)
})
