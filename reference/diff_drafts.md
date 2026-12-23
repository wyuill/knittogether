# Show what the writer changed between two drafts

Compares two versions of a document's Markdown and shows the differences
side by side, so you can see what the writer changed in Word before you
refresh the R output. By default draft blocks are reduced to their
placeholders in both files first, so the R output itself doesn't show up
as a change.

A typical use is to compare the filled Markdown you sent to Word with
the converted Markdown of the version that came back.

A draft block that is broken, for example missing its end fence, can't
be reduced, so you'll get a warning naming its line, as
[`check_drafts()`](https://wyuill.github.io/knittogether/reference/check_drafts.md)
would.

Pandoc wraps long lines, so an edit near the start of a paragraph can
shift every line after it. Convert with
`convert_markdown(pandoc_args = "--wrap=none")` to keep each paragraph
on one line and get a cleaner diff.

The idea comes from `redoc_diff()` in the
[redoc](https://github.com/tribalxg/redoc) package by Noam Ross.

## Usage

``` r
diff_drafts(
  old,
  new,
  ignore_draft = TRUE,
  placeholder_prefix = "placeholder_",
  ...
)
```

## Arguments

- old, new:

  Paths to the earlier and later Markdown files.

- ignore_draft:

  Logical. If `TRUE` (the default), replace each draft block with its
  placeholder in both files before comparing.

- placeholder_prefix:

  The text every placeholder starts with, matched exactly. A placeholder
  is this prefix followed by its ID, so the default `"placeholder_"` and
  the ID `plot` give `placeholder_plot`, and its draft fences are
  `placeholder_start_plot` and `placeholder_end_plot`. Pick a prefix
  that won't turn up by accident in normal writing, such as `"knit_"` or
  `"xyz_"`, and use the same one in every function that asks for it.
  Defaults to `"placeholder_"`.

- ...:

  Passed to
  [`diffobj::diffChr()`](https://rdrr.io/pkg/diffobj/man/diffChr.html),
  for example `mode = "unified"` or `format = "html"`.

## Value

A `Diff` object from the diffobj package. It shows the differences when
printed, in the console or the Viewer pane.

## See also

Other checking:
[`accessibility_scan()`](https://wyuill.github.io/knittogether/reference/accessibility_scan.md),
[`check_drafts()`](https://wyuill.github.io/knittogether/reference/check_drafts.md),
[`validation_report()`](https://wyuill.github.io/knittogether/reference/validation_report.md)

## Examples

``` r
if (FALSE) { # \dontrun{
diff_drafts("draft_sent.md", "draft_returned.md")
} # }
```
