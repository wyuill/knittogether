# The example used in vignette("extended-workflow"), which shows this file as it is. The tests run the vignette's
# example with it, so the code the vignette shows is the code that's tested.

# Writes the example files into `dir`: a Word (or PowerPoint) document with four placeholders, an image, a
# bibliography and a child Quarto file. `pandoc_run` runs Pandoc with a vector of arguments.
create_base_files <- function(
	dir,
	output = "docx",
	child_qmd = TRUE,
	image = TRUE,
	bib = TRUE,
	render = TRUE,
	pandoc_run = pandoc::pandoc_run
) {
	dir.create(dir, showWarnings = FALSE, recursive = TRUE)

	if (child_qmd) {
		child <- c("## Content from a child qmd", "", "```{r}", "plot(1, 1)", "```", "", "The addition of 1 and 1 is `r 1+1`.")
		writeLines(child, file.path(dir, "child_example.qmd"))
	}

	if (image) {
		grDevices::png(file.path(dir, "image.png"), width = 600, height = 400)
		x <- 1:10
		plot(
			x,
			x^2,
			type = "b",
			col = "blue",
			pch = 19,
			main = "Example Image Created in R",
			xlab = "X values",
			ylab = "Y values (squared)"
		)
		grDevices::dev.off()
	}

	if (bib) {
		writeLines(
			c(
				"@book{roseRosesStrategyPreventive2008,",
				"  title = {Rose's {{Strategy}} of {{Preventive Medicine}}},",
				"  author = {Rose, Geoffrey},",
				"  year = 2008,",
				"  publisher = {OUP Oxford},",
				"  isbn = {978-0-19-101559-5}",
				"}"
			),
			file.path(dir, "example.bib")
		)
	}

	example_qmd <- if (output == "docx") {
		r"(---
title: "Example Word Document"
subtitle: "This document is used as a knittogether example"
format: docx
---

# Introduction

Lorem ipsum dolor sit amet.[@roseRosesStrategyPreventive2008]

![Fig 1. A plot](image.png){fig-alt="A image"}

## More info

  -   Lorem ipsum dolor sit amet consectetur adipiscing elit.
  -   Quisque faucibus ex sapien vitae pellentesque sem placerat.
  -   Tempus leo eu aenean sed diam urna tempor.

# Main content

Lorem ipsum dolor sit amet consectetur adipiscing elit. placeholder_total.

  1.  Quisque faucibus ex sapien vitae pellentesque sem placerat.
      1.  In id cursus mi pretium tellus duis convallis.
  2.  Tempus leo eu aenean sed diam urna tempor.

| Col1 | Col2 | Col3 |
|------|------|------|
| A    | 1    | 4    |
| B    | 2    | 5    |
| C    | 3    | 6    |

: Table 1. This is a table

Lorem ipsum dolor sit amet consectetur adipiscing elit.

placeholder_childqmd

Lorem ipsum dolor sit amet consectetur adipiscing elit.

placeholder_1x1plot

Lorem ipsum dolor sit amet consectetur adipiscing elit.

The number of rows in the data set is placeholder_mtcarsrows.
)"
	} else {
		r"(---
title: "Example PowerPoint Presentation"
subtitle: "This presentation is used as a knittogether example"
format: pptx
---

# Introduction

## Background

Lorem ipsum dolor sit amet.

# Main Content

## Dinner

  -   Lorem ipsum dolor sit amet consectetur adipiscing elit.
  -   Quisque faucibus ex sapien vitae pellentesque sem placerat.
  -   Tempus leo eu aenean sed diam urna tempor.

Lorem ipsum dolor sit amet consectetur adipiscing elit. placeholder_total.

  1.  Quisque faucibus ex sapien vitae pellentesque sem placerat.
      1.  In id cursus mi pretium tellus duis convallis.
  2.  Tempus leo eu aenean sed diam urna tempor.

## A plot

placeholder_1x1plot
)"
	}
	qmd <- file.path(dir, "example.qmd")
	writeLines(example_qmd, qmd)

	if (render) {
		# Pandoc finds image.png relative to the folder it runs in
		withr::with_dir(dir, pandoc_run(c("example.qmd", "-f", "markdown", "-o", paste0("example.", output))))
	}
	invisible(file.path(dir, paste0("example.", output)))
}

# The content for the example's four placeholders, each filled in a different way
example_content <- function() {
	# A Quarto file you already have, included as it is
	child <- knittogether::define_content(
		placeholder_id = "childqmd",
		output_mode = "asis",
		content = "{{< include child_example.qmd >}}",
		description = "A plot in a child qmd"
	)

	# A chunk written here
	plot <- knittogether::define_content(
		description = "A plot",
		placeholder_id = "1x1plot",
		output_mode = "chunk",
		content = {
			plot(1, 1)
		},
		chunk_options = list(echo = FALSE, warning = FALSE, message = FALSE, fig.width = 7)
	)

	# An inline value, worked out when the document renders
	inline <- knittogether::define_content(
		description = "Number of rows in mtcars",
		placeholder_id = "mtcarsrows",
		output_mode = "inline",
		content = {
			nrow(mtcars)
		}
	)

	knittogether::placeholder_map(specs = list(child, plot, inline), scalars = list(total = 42))
}
