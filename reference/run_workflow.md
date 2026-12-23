# Convert, clean and fill a document in one call

Runs
[`convert_markdown()`](https://wyuill.github.io/knittogether/reference/convert_markdown.md),
[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)
and
[`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md)
in turn. Each step reads the file the step before it wrote, so if you
give
[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)
a `markdown_output`, that's the file that gets filled.

Give any argument the three functions take, by name, and it goes to
whichever function has it (an argument such as `placeholder_prefix` goes
to both functions that use it). Anything you leave out uses that
function's default. An argument none of them recognises, or one without
a name, is an error, so a typo is caught.

The one exception is `clear_draft`, which defaults to `TRUE` here (it's
`FALSE` in
[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)).
A document coming back from a writer usually holds the draft blocks of
the last round. Clearing them first checks each one, and stops on a
broken block (see `on_problem`) rather than filling around it.
[`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md)
would refresh intact blocks anyway, but without that check. Clearing a
document that has no draft blocks changes nothing, so the first round is
unaffected.

If `input_file` is a folder, the newest Word or PowerPoint file in it is
used (see
[`latest_word_file()`](https://wyuill.github.io/knittogether/reference/latest_word_file.md)).

## Usage

``` r
run_workflow(
  ...,
  input_file,
  markdown_file = "markdown_output.md",
  media_base_dir = ".",
  pandoc_args = NULL,
  pandoc_version = "default",
  track_changes = c("accept", "reject", "all"),
  verbose = FALSE,
  clean_citations = TRUE,
  criticmarkup = c("keep", "accept", "reject"),
  pptx_section_offset = FALSE,
  heading_offset = FALSE,
  clear_draft = TRUE,
  on_problem = c("error", "warn"),
  placeholder_prefix = "placeholder_",
  code_content = list(),
  draft_mode = TRUE,
  fence_style = c("highlight", "bold", "italic", "none"),
  validation_path = NULL,
  log_file = "report.csv",
  html_file = "report.html",
  markdown_output_ext = "md",
  markdown_output = NULL,
  base_name = NULL,
  rounds_dir = "_rounds",
  round_name = NULL,
  render = NULL,
  report = getOption("knittogether.report", "html")
)
```

## Arguments

- ...:

  Not used. Every argument of the three steps is named below, and a
  misspelt or unnamed argument given here is an error, so a typo is
  caught.

- input_file:

  Path to the `.docx` or `.pptx` file.

- markdown_file:

  Path for the Markdown file. Defaults to `"markdown_output.md"`.

- media_base_dir:

  Folder to save images in. Pandoc creates a `media/` folder inside it,
  but only if the document has images. Defaults to `"."`, the working
  directory. Use `NULL` to skip saving images.

- pandoc_args:

  Extra Pandoc arguments, as a string or character vector. For example,
  `"--wrap=none"` keeps each paragraph on one line, and `"-t gfm"` suits
  tables with long text. They're passed to Pandoc as written, so quote
  any path in them yourself. Some Markdown flavours escape citations,
  which `clean_markdown(clean_citations = TRUE)` undoes. Defaults to
  `NULL`.

- pandoc_version:

  Which Pandoc to use, passed to
  [`pandoc::pandoc_run()`](https://cderv.github.io/pandoc/reference/pandoc_run.html).
  Defaults to `"default"`. If that Pandoc is missing or older than 3.8.3
  (needed for PowerPoint), the one bundled with RStudio, Positron or
  Quarto is used instead. It's found where those are usually installed,
  so this works from a plain R session or `Rscript` too.

- track_changes:

  What to do with tracked changes and comments in a Word document:

  - `"accept"` (the default) applies every tracked change, as Word's
    "Accept All" would. Comments are dropped.

  - `"reject"` undoes every tracked change. Comments are dropped.

  - `"all"` keeps the changes and comments for you to review, written as
    [CriticMarkup](https://fletcher.github.io/MultiMarkdown-6/syntax/critic.html):
    `{++added++}`, `{--deleted--}`, and
    `{==commented text==}{>>Author: comment<<}`. Resolve them before
    rendering with `clean_markdown(criticmarkup = "accept")` or
    `"reject"`, or by editing the Markdown.

  This approach, and the Lua filter that writes the CriticMarkup, are
  adapted from the [redoc](https://github.com/tribalxg/redoc) package by
  Noam Ross.

- verbose:

  Logical. If `TRUE`, print the Pandoc command and where images were
  saved. Defaults to `FALSE`.

- clean_citations:

  Logical. If `TRUE`, remove the backslashes Pandoc adds to citations,
  so `\[@key\]` becomes `[@key]` and `\@key` becomes `@key`. Escaped
  brackets that don't contain a citation are left alone. Defaults to
  `TRUE`. Left escaped, a citation is read as plain text inside
  brackets, so a numbered style renders it as `[[1]]`.

- criticmarkup:

  What to do with
  [CriticMarkup](https://fletcher.github.io/MultiMarkdown-6/syntax/critic.html),
  the tracked changes and comments written by
  `convert_markdown(track_changes = "all")`:

  - `"keep"` (the default) leaves it in place for review.

  - `"accept"` applies every change: `{++added++}` is kept,
    `{--deleted--}` is removed and `{~~old~>new~~}` becomes `new`.

  - `"reject"` undoes every change: `{++added++}` is removed,
    `{--deleted--}` is kept and `{~~old~>new~~}` becomes `old`.

  With `"accept"` or `"reject"`, comments (`{>>...<<}`) are removed and
  highlighted text (`{==...==}`) is kept.

- pptx_section_offset:

  Logical. If `TRUE`, move each heading that has text under it down one
  level, up to level 6. In a converted PowerPoint file, that leaves
  Section Header slides at the top level and puts the slides under them.
  Defaults to `FALSE`.

- heading_offset:

  Logical. If `TRUE`, move every heading down one level, up to level 6,
  so a Word "Heading 1" doesn't become the page title in HTML. Applied
  after `pptx_section_offset`. Defaults to `FALSE`.

- clear_draft:

  Logical. If `TRUE`, replace each draft block,
  `placeholder_start_x ... placeholder_end_x`, with its placeholder
  `placeholder_x`, ready for
  [`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md)
  to fill again. `placeholder_prefix` must be the one the draft was
  filled with. Draft blocks written by earlier versions of knittogether,
  `DRAFT_CONTENT_START ... DRAFT_CONTENT_END` with a marker inside, are
  cleared too. Defaults to `FALSE`.

- on_problem:

  What to do when `clear_draft = TRUE` finds a broken draft block. A
  block is broken if it has a start fence with no end, an end fence with
  no start, a second start inside it, or an end fence for another
  placeholder.
  [`check_drafts()`](https://wyuill.github.io/knittogether/reference/check_drafts.md)
  finds the same problems.

  - `"error"` (the default) stops and writes nothing, naming each broken
    block.

  - `"warn"` warns, then clears the blocks that can be cleared. A broken
    block is left as it is: one with no end along with everything after
    it.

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
  Defaults to `NULL`, which writes no report. `run_workflow()` makes a
  fuller report in its round folder, covering every step from the
  writer's file to the rendered document.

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

  Where to write the result, leaving `markdown_file` unchanged. Defaults
  to `NULL`, which writes over `markdown_file`.

- base_name:

  Optional. When `input_file` is a folder, only consider files whose
  names start with this text.

- rounds_dir:

  Folder to keep round folders in. A relative path is taken from the
  folder of `markdown_file`. Defaults to `"_rounds"`. Use `NULL` to keep
  no copies.

- round_name:

  Name for this round's folder. Defaults to `NULL`, which names it after
  `markdown_file` and the time, for example `report_20261217_103000`. A
  folder with this name that already has files is refreshed, as for a
  round run again, with a warning if it held a different returned file.
  The report compares each round with the round that started before it,
  named or timed.

- render:

  Optional path to the Quarto document that includes the filled
  Markdown. If given, it's rendered with
  [`quarto::quarto_render()`](https://quarto-dev.github.io/quarto-r/reference/quarto_render.html)
  after filling, and the output is copied into the round folder as
  `05_rendered`. If Quarto isn't on PATH, the one that comes with
  RStudio or Positron is used. Rendering can be slow, so it's off by
  default (`NULL`). You can also render yourself and copy the output
  into the round folder.

- report:

  What
  [`validation_report()`](https://wyuill.github.io/knittogether/reference/validation_report.md)
  to make in the round folder at the end of the run: `"html"` (a CSV and
  an HTML table), `"csv"` (the CSV only) or `"none"`. Defaults to the
  option `knittogether.report`, or `"html"` if it isn't set. Needs a
  round folder, so nothing is made with `rounds_dir = NULL`.

## Value

The filled Markdown, invisibly, as a character vector with one element
per line.

## Round folders

A round is one trip of the document to the writer and back: the file
they return, and everything made from it. `run_workflow()` keeps a copy
of every stage of each round in a folder of its own, so you can see
later what the writer sent back and what each step made of it.

Running `run_workflow()` again on the same returned file, for example
after fixing your code, is the same round. It refreshes that round's
folder rather than starting a new one: each stage is made again, and the
earlier copies are removed first, so nothing out of date is checked.
`report.csv` is kept and the run is added to it. A returned file counts
as the same if its content is identical, whatever it's called.

By default the folder is `_rounds/<name>_<date>_<time>/` next to
`markdown_file`, named after the time the round started, and holds:

- `01_returned.docx` (or `.pptx`): the writer's file,

- `02_converted.md`: the Markdown
  [`convert_markdown()`](https://wyuill.github.io/knittogether/reference/convert_markdown.md)
  wrote,

- `media/`: the images it saved,

- `03_cleaned.md`: the Markdown after
  [`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md),

- `04_filled.md` (or `.qmd`): the Markdown after
  [`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md),

- `05_rendered.docx` (or another format): the rendered document, if
  `render` is given,

- `report.csv` and `report.html`: the
  [`validation_report()`](https://wyuill.github.io/knittogether/reference/validation_report.md)
  for the round (see `report`).

The files `run_workflow()` writes outside the round folder are the same
as without it, so a Quarto document that includes `markdown_file` works
as before. Quarto ignores folders whose names start with `_`, so the
copies aren't rendered as pages of a Quarto project. The copies include
the writer's drafts and your R output, so if your project uses git you
may want to add `_rounds/` to `.gitignore`.

## See also

Other workflow:
[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md),
[`convert_markdown()`](https://wyuill.github.io/knittogether/reference/convert_markdown.md),
[`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md)

## Examples

``` r
if (FALSE) { # \dontrun{
run_workflow(
  input_file = "drafts",
  base_name = "report",
  markdown_file = "report.md",
  placeholder_prefix = "placeholder_",
  heading_offset = TRUE,
  code_content = placeholder_map(specs = list(plot))
)
} # }
```
