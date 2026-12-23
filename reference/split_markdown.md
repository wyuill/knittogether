# Split a long Markdown file into pages

Cuts a Markdown file at each line that matches `split_pattern`, by
default each level 1 heading, and writes each section as a page in its
own folder. Use it to turn a report written in Word into a multi-page
Quarto website, where the first page is the report's landing page and
each chapter is a page in the side navigation.

Run it on the filled file from
[`run_workflow()`](https://wyuill.github.io/knittogether/reference/run_workflow.md)
or
[`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md),
so placeholders are filled once for the whole report. The writer keeps
editing one Word document, and you split it again each round.

Lines inside code chunks and YAML front matter are never split points,
so a `# comment` in an R chunk is safe.

With `qmd = "separate"` or `"embed"`, each section's heading becomes the
page `title` in its YAML, with an `order` so the pages stay in sequence,
and is removed from the body. Quarto's automatic side navigation
(`contents: <folder>` in `_quarto.yml`) lists the pages in that order.

Moving sections into separate folders breaks anything that points from
one section to another, or to a file beside the document.
`split_markdown()` fixes these:

- **Footnotes.** Pandoc writes every footnote at the end of the
  document. Each one is moved to the page that refers to it, or copied
  to each page if more than one does.

- **Paths** (when `qmd` is `"separate"` or `"embed"`). Relative paths to
  images, linked files and `{{< include >}}` files are rewritten so they
  work from each page's folder. A path is changed only if it points to a
  file that exists beside the source file, so paths from the project
  root (starting `/`) and web addresses are left alone.

- **Links between pages** (when `qmd` is `"separate"` or `"embed"`). A
  link to a heading or bookmark on another page, such as a Word
  cross-reference, is pointed at that page. Links whose target can't be
  found are left alone and listed in a message.

When Quarto renders the site, each page runs in its own R session. So
filled code chunks need their data loaded on every page. Give `setup` a
file that does this, and it's added to the top of each page.

When `output_dir` is one folder, or `NULL` for the working directory,
`split_markdown()` lists the page folders it made in a file inside it
named after the source file, such as `.knittogether-split-report.md`. If
a later run of the same file no longer makes one of them, because a
heading was renamed or removed, the files `split_markdown()` wrote there
are deleted. Otherwise the old page would stay in the site's navigation.
Any other files in that folder are left alone, with a warning. Each
source file has its own list, so two reports split into the same folder
don't remove each other's pages.

## Usage

``` r
split_markdown(
  markdown_file,
  output_dir = NULL,
  split_pattern = "^# ",
  qmd = c("none", "separate", "embed"),
  landing = c("first", "none"),
  setup = NULL
)
```

## Arguments

- markdown_file:

  Path to the Markdown file to split.

- output_dir:

  Where to write the pages. Usually one folder: the landing page goes in
  it, and each other section gets a folder inside it, named after its
  heading. `NULL` (the default) does the same in the working directory.
  Or give one folder per page, landing page first.

- split_pattern:

  A regular expression matching the lines to split at. Defaults to
  `"^# "`, level 1 headings.

- qmd:

  What to write for each page:

  - `"none"` (the default) writes `output.md` and keeps the heading.

  - `"separate"` writes `output.md` and an `index.qmd` that includes it.

  - `"embed"` writes only an `index.qmd`, with the page's Markdown in
    it.

- landing:

  Which part of the document becomes the landing page, written to the
  top of `output_dir` rather than a folder of its own:

  - `"first"` (the default): the first section, for example the summary.
    Its title is the `title` from the document's YAML front matter if it
    has one, otherwise its heading. Anything before the first split
    point is put at the top of it.

  - `"none"`: no landing page. Every section gets a folder, and anything
    before the first split point is saved to `split_preamble.md` beside
    the input file.

  With `"first"`, other fields in the document's YAML front matter go
  into the landing page's YAML. For options every page needs, such as
  `bibliography`, use a `_metadata.yml` file in `output_dir`.

- setup:

  Optional path to a file that loads packages and data for every page:
  an `.R` script, which each page runs with
  [`source()`](https://rdrr.io/r/base/source.html) in a hidden chunk, or
  a `.qmd` or `.md` file, which each page includes. Needs `qmd` to be
  `"separate"` or `"embed"`.

## Value

A character vector of paths to the page files, landing page first. With
`landing = "none"`, if there was content before the first split point,
the path to `split_preamble.md` comes first.

## Examples

``` r
if (FALSE) { # \dontrun{
# Fill the report, then split it into a website section
run_workflow(input_file = "report.docx", markdown_file = "report.md", code_content = content)
split_markdown(
  "report.md",
  output_dir = "reports/my-report",
  qmd = "separate",
  setup = "R/setup.R"
)
} # }
```
