# Check every placeholder through each stage of a round

Makes a table with one row for each placeholder in the document, showing
what happened to it at each stage of a round: whether the writer's file
still has it in an intact draft block, whether it was cleared and
filled, and whether the rendered document has its output. It also flags
placeholders that moved, were copied, or whose output changed, so you
can check them before sending the next draft.

[`run_workflow()`](https://wyuill.github.io/knittogether/reference/run_workflow.md)
makes this report at the end of each run, in the round folder. You can
also run it yourself on a round folder, or on any of the stage files.

## Usage

``` r
validation_report(
  code_content = list(),
  round_dir = NULL,
  returned = NULL,
  cleaned = NULL,
  filled = NULL,
  rendered = NULL,
  previous = NULL,
  output_dir = round_dir,
  csv_file = "report.csv",
  html_file = "report.html",
  placeholder_prefix = "placeholder_"
)
```

## Arguments

- code_content:

  The content for each placeholder, as made by
  [`placeholder_map()`](https://wyuill.github.io/knittogether/reference/placeholder_map.md).

- round_dir:

  A round folder made by
  [`run_workflow()`](https://wyuill.github.io/knittogether/reference/run_workflow.md).
  Any stage file you don't give is taken from it, and the previous round
  is found beside it. If the folder has a rendered `.docx` or `.pptx`
  but no `05_rendered.md`, it's converted first. Defaults to `NULL`.

- returned, cleaned, filled, rendered, previous:

  Paths to the Markdown of each stage, to use instead of a round folder
  or as well as one. `previous` is the previous round's rendered
  Markdown, or its filled Markdown. Outputs are only compared with a
  rendered one: a file that still holds chunks or inline R code is taken
  as filled.

- output_dir:

  Folder to write the report to. Defaults to `round_dir`. If both are
  `NULL`, nothing is written.

- csv_file, html_file:

  File names for the report, inside `output_dir`. The CSV has one row
  per placeholder and stage, and each run is added to it, so it keeps a
  history. The HTML is a table of the latest run, and needs the
  `reactable` and `htmlwidgets` packages. Set either to `NULL` to skip
  it. Defaults to `"report.csv"` and `"report.html"`.

- placeholder_prefix:

  The text every placeholder starts with, matched exactly. A placeholder
  is this prefix followed by its ID, so the default `"placeholder_"` and
  the ID `plot` give `placeholder_plot`, and its draft fences are
  `placeholder_start_plot` and `placeholder_end_plot`. Pick a prefix
  that won't turn up by accident in normal writing, such as `"knit_"` or
  `"xyz_"`, and use the same one in every function that asks for it.
  Defaults to `"placeholder_"`.

## Value

The report, invisibly, as a data frame with one row per placeholder
occurrence.

## Stages

- **Code**: the content for the placeholder is defined in
  `code_content`. Flagged if its code changed since the last report.

- **Returned**: the writer's file, converted. The placeholder is in an
  intact draft block, in the same place as in the previous round.

- **Cleaned**: back to a bare placeholder, ready to fill.

- **Filled**: replaced with its content, in a draft block.

- **Rendered**: the rendered document has output for it, with no R
  error. Only a Word or PowerPoint render is checked, because that's the
  file that goes back to the writer and is compared with next round. An
  HTML or PDF render is left as `not_run`, with a note saying why.

Each stage is marked one of:

- `ok`.

- `warn`: worth a look. For example, it moved, was copied, its output
  changed, or a tracked change deletes it.

- `problem`: for example, it's missing, its draft block is broken, it
  has no content defined, or it wasn't filled.

- `not_run`: there's no file for that stage.

To tell whether a placeholder is missing or has moved, the report
compares with the previous round: its rendered document if there is one,
otherwise its filled Markdown.

To tell whether an output changed, the report compares a fingerprint of
it: a short code worked out from the image file for a plot, or from the
text for anything else. An image file can change even when the plot
looks the same, for example on another computer or when Word compresses
pictures. So a changed output is only ever a `warn`.

## Placeholders used more than once

Each use of a placeholder gets a row of its own, numbered in the
`occurrence` column. Each use is matched with the same use in the
previous round by the words right next to it, up to eight on each side,
keeping their order. So if the writer deletes the second of three, it's
the second that is reported missing, along with the text it used to sit
between, and the other two are `ok`.

A use only counts as moved when the word right next to it changed on
both sides. An edit elsewhere in the sentence isn't flagged, but the new
text around it is shown in `context_now`.

Two uses with the same words around them, such as the same phrase in two
table cells, can't be told apart. They are matched in order. The same
happens when the text around them has been rewritten. The number
reported missing is still right, but the row may point at the wrong use.

## Columns

- `placeholder`, `id` and `occurrence`: which use of which placeholder
  the row is about.

- `description` and `code`: from `code_content`.

- `code_status`, `returned_status`, `cleaned_status`, `filled_status`
  and `rendered_status`: the stages above.

- `overall`: the worst of those.

- `value`: its output in the rendered document. Empty if there's no
  rendered stage.

- `fingerprint`: the fingerprint of that output.

- `output_changed`: whether the output differs from the previous round's
  rendered document.

- `location`: the heading it sits under.

- `context_before` and `context_after`: the text either side of it in
  the previous round, or in the earliest stage there is.

- `context_now`: the text around it in the writer's file. Only filled in
  when it's different.

- `notes`: why a stage isn't `ok`, or anything else worth knowing, such
  as that the writer added the placeholder.

## See also

Other checking:
[`accessibility_scan()`](https://wyuill.github.io/knittogether/reference/accessibility_scan.md),
[`check_drafts()`](https://wyuill.github.io/knittogether/reference/check_drafts.md),
[`diff_drafts()`](https://wyuill.github.io/knittogether/reference/diff_drafts.md)

## Examples

``` r
if (FALSE) { # \dontrun{
validation_report(content, round_dir = "_rounds/report_20261217_103000")
} # }
```
