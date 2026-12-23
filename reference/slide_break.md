# Start a new slide

Returns `---`, which starts a new slide, when the document is being
rendered to PowerPoint. In every other format, including Word and HTML,
it returns nothing, so the same document can render to all of them. Use
it in inline code, `` `r slide_break()` ``, or as the `break_fun` of
[`auto_slide_break()`](https://wyuill.github.io/knittogether/reference/auto_slide_break.md).

## Usage

``` r
slide_break()
```

## Value

`"---"` in PowerPoint output, marked to be written into the document as
it is, so a chunk can return it without `output: asis`. Otherwise
`NULL`.

## See also

Other PowerPoint:
[`add_pptx_backgrounds_to_headers()`](https://wyuill.github.io/knittogether/reference/add_pptx_backgrounds_to_headers.md),
[`auto_slide_break()`](https://wyuill.github.io/knittogether/reference/auto_slide_break.md),
[`insert_slide_break()`](https://wyuill.github.io/knittogether/reference/insert_slide_break.md),
[`pptx_col_start()`](https://wyuill.github.io/knittogether/reference/pptx_col_start.md),
[`pptx_section_slide()`](https://wyuill.github.io/knittogether/reference/pptx_section_slide.md)

## Examples

``` r
# Outside a PowerPoint render this returns NULL
slide_break()
```
