# Fill placeholders with R content

Puts the content from `code_content` in place of each placeholder in a
Markdown file. A placeholder is `placeholder_prefix` followed by an ID,
such as `placeholder_plot`. The code isn't run here. It's written into
the Markdown as inline R or a chunk, and runs when Quarto renders the
document.

In draft mode each piece of content is put between two fences that name
its placeholder. A chunk's draft block looks like this:

    placeholder_start_plot
    <chunk>
    placeholder_end_plot

An inline value's block goes on one line,
`placeholder_start_total <value> placeholder_end_total`, so it doesn't
break the heading or table cell it sits in. So does asis text whose
placeholder shares its line with other text. Asis text whose placeholder
is alone on its line is laid out like a chunk.

When the document comes back from Word, the fences let
[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)
turn the content back into its placeholder, ready to fill again.
[`vignette("knittogether")`](https://wyuill.github.io/knittogether/articles/knittogether.md)
explains this round trip.

A writer can type a placeholder as a bare `placeholder_plot`, or as an
empty pair of fences, `placeholder_start_plot placeholder_end_plot`.
Both are filled the same way.

A chunk only runs if its placeholder is on a line of its own. If a chunk
placeholder shares its line with other text, for example inside a
sentence, heading or table cell, you'll get a warning naming the line.
The placeholder is still filled, so fix the document and run again.

A draft block left by an earlier run that is broken, for example missing
its end fence, can't be turned back into its placeholder, so you'll get
a warning naming its line, as
[`check_drafts()`](https://wyuill.github.io/knittogether/reference/check_drafts.md)
would. The file is still filled. In a round with Word,
`clean_markdown(clear_draft = TRUE)` stops on broken blocks before this
point.

Placeholders are found anywhere in the file, including inside code
chunks and inline code.

## Usage

``` r
replace_placeholders(
  markdown_file,
  placeholder_prefix = "placeholder_",
  code_content = list(),
  draft_mode = TRUE,
  fence_style = c("highlight", "bold", "italic", "none"),
  validation_path = NULL,
  log_file = "report.csv",
  html_file = "report.html",
  markdown_output_ext = "md",
  markdown_output = NULL
)
```

## Arguments

- markdown_file:

  Path to the Markdown file to fill.

- placeholder_prefix:

  The text every placeholder starts with, matched exactly. A placeholder
  is this prefix followed by its ID, so the default `"placeholder_"` and
  the ID `plot` give `placeholder_plot`, and its draft fences are
  `placeholder_start_plot` and `placeholder_end_plot`. Pick a prefix
  that won't turn up by accident in normal writing, such as `"knit_"` or
  `"xyz_"`, and use the same one in every function that asks for it.
  Defaults to `"placeholder_"`.

- code_content:

  The content for each placeholder, as made by
  [`placeholder_map()`](https://wyuill.github.io/knittogether/reference/placeholder_map.md).

- draft_mode:

  Logical. If `TRUE` (the default), put each piece of content between
  draft fences. Keep this on while the document is still going back and
  forth with Word. If `FALSE`, only the content is written, so you can
  make the final version straight from a draft. Nothing is then left to
  show where the content came from, so it can't be refreshed after
  another round in Word.

  Either way, draft blocks left in the file by an earlier run are turned
  back into their placeholders and filled again. Running twice refreshes
  the content rather than putting one block inside another. A block
  whose placeholder isn't in `code_content` is left as a bare
  placeholder.

- fence_style:

  How the draft fences are styled, so the writer can see where R output
  starts and ends. Word styles can't be made from Markdown, and neither
  can colour, so this is one of:

  - `"highlight"` (the default) highlights the fences in Word, and marks
    them in HTML.

  - `"bold"` or `"italic"` sets them in bold or italic.

  - `"none"` leaves them as plain text.

  The styling is removed again by
  [`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)
  and when a draft block is cleared, so it never builds up. It does
  nothing when `draft_mode = FALSE`.

- validation_path:

  Folder for a
  [`validation_report()`](https://wyuill.github.io/knittogether/reference/validation_report.md)
  that compares the Markdown before and after filling. It lists which
  placeholders were filled, which have no content defined, which content
  has no placeholder, and whose code has changed since the last report.
  Defaults to `NULL`, which writes no report.
  [`run_workflow()`](https://wyuill.github.io/knittogether/reference/run_workflow.md)
  makes a fuller report in its round folder, covering every step from
  the writer's file to the rendered document.

- log_file, html_file:

  File names for the CSV and HTML versions of the report, written inside
  `validation_path`. Set either to `NULL` to skip it. Defaults to
  `"report.csv"` and `"report.html"`, the names
  [`validation_report()`](https://wyuill.github.io/knittogether/reference/validation_report.md)
  uses.

- markdown_output_ext:

  Extension for the output file when `markdown_output` isn't given.
  Defaults to `"md"`. Use `"qmd"` if Quarto complains about executable
  code in a `.md` file.

- markdown_output:

  Where to write the result, leaving the input file unchanged. Defaults
  to `NULL`, which writes beside `markdown_file` with the same name and
  the extension `markdown_output_ext`. With the default `"md"`, that
  writes over `markdown_file`. If `markdown_output` already exists, it's
  written over with a warning. Use
  [`timestamped_path()`](https://wyuill.github.io/knittogether/reference/timestamped_path.md)
  to keep earlier versions.

## Value

The filled Markdown, invisibly, as a character vector with one element
per line.

## See also

[`define_content()`](https://wyuill.github.io/knittogether/reference/define_content.md),
[`placeholder_map()`](https://wyuill.github.io/knittogether/reference/placeholder_map.md),
[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)

Other workflow:
[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md),
[`convert_markdown()`](https://wyuill.github.io/knittogether/reference/convert_markdown.md),
[`run_workflow()`](https://wyuill.github.io/knittogether/reference/run_workflow.md)

## Examples

``` r
if (FALSE) { # \dontrun{
plot <- define_content(
  placeholder_id = "plot",
  description = "Car weight against fuel economy",
  output_mode = "chunk",
  content = { plot(mtcars$wt, mtcars$mpg) },
  chunk_options = list(echo = FALSE)
)

# While the document is still a draft
replace_placeholders(
  markdown_file = "draft.md",
  placeholder_prefix = "placeholder_",
  code_content = placeholder_map(specs = list(plot)),
  validation_path = "validation"
)

# The final version
replace_placeholders(
  markdown_file = "draft.md",
  placeholder_prefix = "placeholder_",
  code_content = placeholder_map(specs = list(plot)),
  draft_mode = FALSE
)
} # }
```
