# Tidy converted Markdown for Quarto

Fixes what Word and PowerPoint leave behind after
[`convert_markdown()`](https://wyuill.github.io/knittogether/reference/convert_markdown.md),
so the Markdown works in Quarto. They run in this order:

1.  Accept or reject tracked changes kept by
    `convert_markdown(track_changes = "all")`.

2.  Remove Word styling and formatting from placeholders and draft
    fences, so `[placeholder_total]{custom-style="MyStyle"}`,
    highlighted `[placeholder_total]{.mark}` or `**placeholder_total**`
    becomes `placeholder_total`. This always runs: styling left on a
    placeholder would end up around its R output, and
    [`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md)
    writes the fences' own style afresh each time it fills. Only
    placeholders and fences are changed.

3.  Turn draft blocks written by
    [`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md)
    back into their placeholders, ready to fill again.

4.  Remove the escaping Pandoc adds to citations.

5.  Move headings down a level: all of them, or only PowerPoint slides
    under a section.

The first four fixes work on the whole file, including code chunks and
inline code, so a placeholder, `\@` or CriticMarkup written in code is
changed too. The heading fixes skip code and YAML, so `# comments` and
`#|` options are never moved.

## Usage

``` r
clean_markdown(
  markdown_file,
  clean_citations = TRUE,
  criticmarkup = c("keep", "accept", "reject"),
  pptx_section_offset = FALSE,
  heading_offset = FALSE,
  clear_draft = FALSE,
  on_problem = c("error", "warn"),
  placeholder_prefix = "placeholder_",
  markdown_output = NULL
)
```

## Arguments

- markdown_file:

  Path to the Markdown file to clean.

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

- markdown_output:

  Where to write the result, leaving `markdown_file` unchanged. Defaults
  to `NULL`, which writes over `markdown_file`.

## Value

The cleaned lines, invisibly.

## See also

Other workflow:
[`convert_markdown()`](https://wyuill.github.io/knittogether/reference/convert_markdown.md),
[`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md),
[`run_workflow()`](https://wyuill.github.io/knittogether/reference/run_workflow.md)

## Examples

``` r
if (FALSE) { # \dontrun{
# After converting a Word document for the first time
clean_markdown(
  "draft.md",
  placeholder_prefix = "placeholder_",
  heading_offset = TRUE,
  clean_citations = TRUE
)

# After the writer has edited a filled draft
clean_markdown(
  "draft.md",
  placeholder_prefix = "placeholder_",
  clear_draft = TRUE
)

# After reviewing the writer's tracked changes
clean_markdown("draft.md", criticmarkup = "accept")
} # }
```
