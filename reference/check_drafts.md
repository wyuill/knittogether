# Find broken draft blocks before clearing them

Checks a Markdown file for draft blocks that
[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)
can't turn back into placeholders. This happens when a writer deletes,
moves or retypes a draft fence, such as `placeholder_end_plot`, in Word.
Run it on the converted Markdown before
`clean_markdown(clear_draft = TRUE)`, and fix any problems it finds in
the Word document or the Markdown.

It reports these problems:

- `"start-without-end"`: a start fence, such as
  `placeholder_start_plot`, with no end fence after it.
  [`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)
  can't clear this block, or anything after it.

- `"end-without-start"`: an end fence with no start fence before it. It
  is left in the text.

- `"nested-start"`: a second start fence before the first block has
  ended.
  [`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)
  can't clear the block.

- `"mismatched-end"`: a block that ends with the end fence for another
  placeholder, such as
  `placeholder_start_plot ... placeholder_end_table`. It can't be
  cleared.

- `"old-format"`: a draft block from knittogether 0.1,
  `DRAFT_CONTENT_START ... DRAFT_CONTENT_END`, that can't be converted
  to fences because it has no placeholder in it, or a
  `DRAFT_CONTENT_END` with no start. Old blocks that do have a
  placeholder are converted without a problem.

- `"chunk-not-alone"`, only if you give `code_content`: a placeholder
  filled with a code chunk that shares its line with other text, for
  example inside a sentence, heading or table cell. knitr only runs a
  chunk that starts on a line of its own, so the chunk wouldn't run.

## Usage

``` r
check_drafts(
  markdown_file,
  placeholder_prefix = "placeholder_",
  code_content = NULL
)
```

## Arguments

- markdown_file:

  Path to the Markdown file to check.

- placeholder_prefix:

  The text every placeholder starts with, matched exactly. A placeholder
  is this prefix followed by its ID, so the default `"placeholder_"` and
  the ID `plot` give `placeholder_plot`, and its draft fences are
  `placeholder_start_plot` and `placeholder_end_plot`. Pick a prefix
  that won't turn up by accident in normal writing, such as `"knit_"` or
  `"xyz_"`, and use the same one in every function that asks for it.
  Defaults to `"placeholder_"`.

- code_content:

  Optional. The content for each placeholder, as made by
  [`placeholder_map()`](https://wyuill.github.io/knittogether/reference/placeholder_map.md).
  If given, placeholders filled with a chunk are checked to be on a line
  of their own. Run this check on a file whose draft blocks have been
  cleared, or on the writer's first draft.

## Value

A data frame with one row per problem and columns `line`, `issue` and
`snippet`. A problem with a draft block is reported on the line where
the block starts, even when the stray fence is further down, since
that's the block the writer needs to look at. A block can have more than
one problem. It has no rows if nothing is wrong.

## See also

Other checking:
[`accessibility_scan()`](https://wyuill.github.io/knittogether/reference/accessibility_scan.md),
[`diff_drafts()`](https://wyuill.github.io/knittogether/reference/diff_drafts.md),
[`validation_report()`](https://wyuill.github.io/knittogether/reference/validation_report.md)

## Examples

``` r
md <- tempfile(fileext = ".md")
writeLines(c(
  "Total: placeholder_start_total 32 placeholder_end_total",
  "",
  "placeholder_start_plot",
  "A block whose end fence was deleted"
), md)
check_drafts(md)
#> ! Found 1 problem in /tmp/RtmpctHD55/file198d1b08d223.md.
#>   line             issue                snippet
#> 1    3 start-without-end placeholder_start_plot
```
