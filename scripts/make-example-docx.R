# Rebuilds inst/extdata/placeholder_styling_example.docx (run from the package root).
#
#   source("scripts/make-example-docx.R")
#
# The document shows writers the ways they can style placeholders and draft fences, all of which clean_markdown()
# removes. Tests and vignette("office-styling") use it, so keep its placeholder IDs in step with
# tests/testthat/test-example-docx.R and tests/testthat/test-round-trip.R.

md <- c(
	"# Styling placeholders and fences",
	"",
	"Placeholders and draft fences are plain text, so you can style them to make them easier to spot.",
	"knittogether removes the styling when the document comes back, so none of it ends up around the R output.",
	"",
	"## Ways to style a placeholder",
	"",
	"- Bold: **placeholder_bold**",
	"- Highlighted: [placeholder_highlight]{.mark}",
	"- A character style of your own: [placeholder_styled]{custom-style=\"Placeholder\"}",
	"- Between brackets: \u27E6placeholder_bracketed\u27E7",
	"- Superscript: ^placeholder_super^",
	"",
	"Don't hide placeholders or fences with Word's Hidden font setting. Text you can't see is easy to delete by accident.",
	"",
	"## A filled draft block",
	"",
	"There are **placeholder_start_total** 32 **placeholder_end_total** cars in the data.",
	"",
	"Edit around the fences, but leave the fences themselves in place.",
	"",
	"## Example placeholders",
	"",
	"The number of rows in mtcars is placeholder_nmtcars.",
	"",
	"placeholder_mtcarsplot"
)

src <- tempfile(fileext = ".md")
writeLines(md, src, useBytes = TRUE)
out <- file.path("inst", "extdata", "placeholder_styling_example.docx")
pandoc::pandoc_convert(file = src, from = "markdown", to = "docx", output = normalizePath(out, mustWork = FALSE))
message("Wrote ", out)
