# Extended workflow

This is a complete example you can copy into an R script or Quarto
document and run. It uses a Word document with an image, a table, a
citation and four placeholders, and shows a child Quarto file, a chunk,
an inline value and a plain value side by side.

If you haven’t already, read
[`vignette("knittogether")`](https://wyuill.github.io/knittogether/articles/knittogether.md)
first. It explains the terms used here and how to work back and forth
with Word.

## Example files

In practice a colleague would give you this file, but so that the
example can run anywhere, the code below creates a Word document, along
with an image, a bibliography and a child Quarto file. Everything goes
into a temporary folder, which is why the paths below are wrapped in
`file.path(temp_dir, ...)`. You won’t need that in your own work.

> **Code to create the example files**
>
> `create_base_files()` can also make a PowerPoint version with
> `output = "pptx"`. That needs Pandoc 3.8.3 or later.
>
> Code
>
> ``` r
>
> # The example used in vignette("extended-workflow"), which shows this file as it is. The tests run the vignette's
> # example with it, so the code the vignette shows is the code that's tested.
>
> # Writes the example files into `dir`: a Word (or PowerPoint) document with four placeholders, an image, a
> # bibliography and a child Quarto file. `pandoc_run` runs Pandoc with a vector of arguments.
> create_base_files <- function(
>     dir,
>     output = "docx",
>     child_qmd = TRUE,
>     image = TRUE,
>     bib = TRUE,
>     render = TRUE,
>     pandoc_run = pandoc::pandoc_run
> ) {
>     dir.create(dir, showWarnings = FALSE, recursive = TRUE)
>
>     if (child_qmd) {
>         child <- c("## Content from a child qmd", "", "```{r}", "plot(1, 1)", "```", "", "The addition of 1 and 1 is `r 1+1`.")
>         writeLines(child, file.path(dir, "child_example.qmd"))
>     }
>
>     if (image) {
>         grDevices::png(file.path(dir, "image.png"), width = 600, height = 400)
>         x <- 1:10
>         plot(
>             x,
>             x^2,
>             type = "b",
>             col = "blue",
>             pch = 19,
>             main = "Example Image Created in R",
>             xlab = "X values",
>             ylab = "Y values (squared)"
>         )
>         grDevices::dev.off()
>     }
>
>     if (bib) {
>         writeLines(
>             c(
>                 "@book{roseRosesStrategyPreventive2008,",
>                 "  title = {Rose's {{Strategy}} of {{Preventive Medicine}}},",
>                 "  author = {Rose, Geoffrey},",
>                 "  year = 2008,",
>                 "  publisher = {OUP Oxford},",
>                 "  isbn = {978-0-19-101559-5}",
>                 "}"
>             ),
>             file.path(dir, "example.bib")
>         )
>     }
>
>     example_qmd <- if (output == "docx") {
>         r"(---
> title: "Example Word Document"
> subtitle: "This document is used as a knittogether example"
> format: docx
> ---
>
> # Introduction
>
> Lorem ipsum dolor sit amet.[@roseRosesStrategyPreventive2008]
>
> ![Fig 1. A plot](image.png){fig-alt="A image"}
>
> ## More info
>
>   -   Lorem ipsum dolor sit amet consectetur adipiscing elit.
>   -   Quisque faucibus ex sapien vitae pellentesque sem placerat.
>   -   Tempus leo eu aenean sed diam urna tempor.
>
> # Main content
>
> Lorem ipsum dolor sit amet consectetur adipiscing elit. placeholder_total.
>
>   1.  Quisque faucibus ex sapien vitae pellentesque sem placerat.
>       1.  In id cursus mi pretium tellus duis convallis.
>   2.  Tempus leo eu aenean sed diam urna tempor.
>
> | Col1 | Col2 | Col3 |
> |------|------|------|
> | A    | 1    | 4    |
> | B    | 2    | 5    |
> | C    | 3    | 6    |
>
> : Table 1. This is a table
>
> Lorem ipsum dolor sit amet consectetur adipiscing elit.
>
> placeholder_childqmd
>
> Lorem ipsum dolor sit amet consectetur adipiscing elit.
>
> placeholder_1x1plot
>
> Lorem ipsum dolor sit amet consectetur adipiscing elit.
>
> The number of rows in the data set is placeholder_mtcarsrows.
> )"
>     } else {
>         r"(---
> title: "Example PowerPoint Presentation"
> subtitle: "This presentation is used as a knittogether example"
> format: pptx
> ---
>
> # Introduction
>
> ## Background
>
> Lorem ipsum dolor sit amet.
>
> # Main Content
>
> ## Dinner
>
>   -   Lorem ipsum dolor sit amet consectetur adipiscing elit.
>   -   Quisque faucibus ex sapien vitae pellentesque sem placerat.
>   -   Tempus leo eu aenean sed diam urna tempor.
>
> Lorem ipsum dolor sit amet consectetur adipiscing elit. placeholder_total.
>
>   1.  Quisque faucibus ex sapien vitae pellentesque sem placerat.
>       1.  In id cursus mi pretium tellus duis convallis.
>   2.  Tempus leo eu aenean sed diam urna tempor.
>
> ## A plot
>
> placeholder_1x1plot
> )"
>     }
>     qmd <- file.path(dir, "example.qmd")
>     writeLines(example_qmd, qmd)
>
>     if (render) {
>         # Pandoc finds image.png relative to the folder it runs in
>         withr::with_dir(dir, pandoc_run(c("example.qmd", "-f", "markdown", "-o", paste0("example.", output))))
>     }
>     invisible(file.path(dir, paste0("example.", output)))
> }
>
> # The content for the example's four placeholders, each filled in a different way
> example_content <- function() {
>     # A Quarto file you already have, included as it is
>     child <- knittogether::define_content(
>         placeholder_id = "childqmd",
>         output_mode = "asis",
>         content = "{{< include child_example.qmd >}}",
>         description = "A plot in a child qmd"
>     )
>
>     # A chunk written here
>     plot <- knittogether::define_content(
>         description = "A plot",
>         placeholder_id = "1x1plot",
>         output_mode = "chunk",
>         content = {
>             plot(1, 1)
>         },
>         chunk_options = list(echo = FALSE, warning = FALSE, message = FALSE, fig.width = 7)
>     )
>
>     # An inline value, worked out when the document renders
>     inline <- knittogether::define_content(
>         description = "Number of rows in mtcars",
>         placeholder_id = "mtcarsrows",
>         output_mode = "inline",
>         content = {
>             nrow(mtcars)
>         }
>     )
>
>     knittogether::placeholder_map(specs = list(child, plot, inline), scalars = list(total = 42))
> }
> ```
>
> ``` r
>
> library(knittogether)
> # Use a temporary folder for this example
> temp_dir <- file.path(tempdir(), "knittogether_vignette_workflow")
> create_base_files(temp_dir)
> ```

## Convert

Turn the Word document into Markdown. The image goes into a `media/`
folder inside `media_base_dir`.

``` r

knittogether::convert_markdown(
  input_file = file.path(temp_dir, "example.docx"),
  markdown_file = file.path(temp_dir, "example.md"),
  media_base_dir = file.path(temp_dir, "workflow")
)
```

This document is simple, so the default settings are fine. Tables with
long text or line breaks inside cells may convert better as
GitHub-flavoured Markdown, which you can ask for with
`pandoc_args = "-t gfm"`. For full control over Pandoc, call
[`pandoc::pandoc_run()`](https://cderv.github.io/pandoc/reference/pandoc_run.html)
yourself. Other Markdown flavours can leave extra escaping behind, which
[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)
then needs to tidy up.

## Clean

``` r

knittogether::clean_markdown(
  markdown_file = file.path(temp_dir, "example.md"),
  placeholder_prefix = "placeholder_",
  heading_offset = TRUE,
  clean_citations = TRUE
)
```

`heading_offset = TRUE` moves each heading down a level, so the Word
“Heading 1” sections don’t compete with the page title in HTML.
`clean_citations = TRUE` removes the extra `\` that Pandoc puts in front
of citation brackets.

## Define the content

There are four placeholders in the document, each filled in a different
way:

``` r

# A Quarto file you already have, included as it is
child <- knittogether::define_content(
  placeholder_id = "childqmd",
  output_mode = "asis",
  content = "{{< include child_example.qmd >}}",
  description = "A plot in a child qmd")

# A chunk written here
plot <- knittogether::define_content(
  description = "A plot",
  placeholder_id = "1x1plot",
  output_mode = "chunk",
  content = { plot(1, 1) },
  chunk_options = list(echo = FALSE, warning = FALSE, message = FALSE, fig.width = 7))

# An inline value, worked out when the document renders
inline <- knittogether::define_content(
  description = "Number of rows in mtcars",
  placeholder_id = "mtcarsrows",
  output_mode = "inline",
  content = { nrow(mtcars) })

map <- knittogether::placeholder_map(
  specs = list(child, plot, inline),
  scalars = list(total = 42)
)
```

`total` is a scalar: a plain value passed straight to
[`placeholder_map()`](https://wyuill.github.io/knittogether/reference/placeholder_map.md).
Scalars are quick, but they can only go inline and they don’t carry a
description, so the validation report tells you less about them. You can
also define a scalar with
[`define_content()`](https://wyuill.github.io/knittogether/reference/define_content.md)
and pass it to
[`placeholder_map()`](https://wyuill.github.io/knittogether/reference/placeholder_map.md)
in `specs` if you want a description.

`childqmd` uses `"asis"`, which writes its content exactly as given:
here an include of `child_example.qmd`, a Quarto file beside
`example.md`. Included files run in the same session as the main
document, so any data they use must already be loaded before the include
runs.

To keep a chunk you define in R out of the main Markdown, give it
`chunk_options = list(as_child = TRUE)`. It’s then written to a file of
its own, `child_<id>.qmd` (in `child_dir` if you set one), and included
from there.

## Fill the placeholders

This example goes straight to the final version, so draft mode is off.
For a draft you’ll send back to Word, leave it at its default. See
“Going back and forth with Word” in
[`vignette("knittogether")`](https://wyuill.github.io/knittogether/articles/knittogether.md).

``` r

knittogether::replace_placeholders(
  markdown_file = file.path(temp_dir, "example.md"),
  placeholder_prefix = "placeholder_",
  validation_path = file.path(temp_dir, "validation"),
  code_content = map,
  draft_mode = FALSE
)
```

The end of the Markdown now looks like this:

```` markdown
Lorem ipsum dolor sit amet consectetur adipiscing elit.

{{< include child_example.qmd >}}

Lorem ipsum dolor sit amet consectetur adipiscing elit.

```{r 1x1plot, echo=FALSE, warning=FALSE, message=FALSE, fig.width=7}
plot(1, 1)
```

Lorem ipsum dolor sit amet consectetur adipiscing elit.

The number of rows in the data set is `r { nrow(mtcars) }`.
````

## Check the output

Because `validation_path` was set, the `validation/` folder now has a
[`validation_report()`](https://wyuill.github.io/knittogether/reference/validation_report.md).
It’s a CSV listing each placeholder, whether it was filled, whether it
has content defined, and whether its code changed since the last run. If
the reactable and htmlwidgets packages are installed, there’s also an
HTML table you can search and sort.

Draft mode is off in this example, so the report can’t see which
placeholder each output came from, and it marks the filled stage as not
checked. With the defaults, or with
[`run_workflow()`](https://wyuill.github.io/knittogether/reference/run_workflow.md),
it checks every stage of the round.

## Render

Include the Markdown in a Quarto document and render it to whatever
format you need:

``` markdown
---
format: docx
bibliography: example.bib
---

{{< include example.md >}}
```

The Quarto document must be in the same folder as `example.md`, so the
include and the child file paths work.

## Long documents

A long report can work better as several web pages, with a landing page
and one page per chapter in the side navigation. The writer still works
in one Word document. You fill it as usual, then split the filled
Markdown with
[`split_markdown()`](https://wyuill.github.io/knittogether/reference/split_markdown.md):

``` r

knittogether::split_markdown(
  file.path(temp_dir, "example.md"),
  output_dir = file.path(temp_dir, "report"),
  split_pattern = "^## ",
  qmd = "separate"
)
```

`split_pattern` is `"^## "` here because `heading_offset = TRUE` moved
the Word “Heading 1” sections down to level 2 earlier. Without
`heading_offset`, the default `"^# "` splits at the Word “Heading 1”
sections.

The first section (“Introduction” here) becomes the landing page,
`report/index.qmd`. Each later top-level heading gets a folder named
after it, such as `report/main-content/index.qmd`. Each page’s heading
becomes its `title`, and an `order` keeps the pages in sequence. Use
`landing = "none"` to give every section its own folder.

Putting sections in separate folders breaks anything that points from
one section to another, or to a file beside the document. So
[`split_markdown()`](https://wyuill.github.io/knittogether/reference/split_markdown.md)
also:

- moves each footnote to the page that refers to it, since Pandoc puts
  them all at the end,
- rewrites relative paths to images, linked files and includes, so they
  work from each page’s folder,
- points links to headings and bookmarks on other pages, such as Word
  cross-references, at those pages.

### Loading data on every page

Quarto renders each page in its own R session, so a filled chunk on the
third page can’t see objects made on the first. Put the code that loads
packages and data in a script and pass it as `setup`. Each page then
runs it in a hidden chunk before its content:

``` r

split_markdown(
  "report.md",
  output_dir = "reports/my-report",
  qmd = "separate",
  setup = "R/setup.R"
)
```

### Adding the pages to a Quarto website

[`split_markdown()`](https://wyuill.github.io/knittogether/reference/split_markdown.md)
doesn’t change your site’s `_quarto.yml`. Add a sidebar that lists the
report’s folder, and Quarto lists the pages in their `order`:

``` yaml
website:
  sidebar:
    - title: "My report"
      contents: reports/my-report
```

For options every page needs, such as the bibliography, put a
`_metadata.yml` file in the report’s folder:

``` yaml
bibliography: ../../references.bib
```

Each round, split the newly filled Markdown again. If a chapter has been
renamed or removed, the files
[`split_markdown()`](https://wyuill.github.io/knittogether/reference/split_markdown.md)
wrote for its old page are deleted, so it doesn’t stay in the
navigation.

If you’d rather keep one Markdown file, the
[quarto-external](https://github.com/mcanouil/quarto-external) extension
can pull a single section into a page with
`{{< external example.md#section >}}`.
