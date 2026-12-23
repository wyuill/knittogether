# Split a slide into two columns

Put `pptx_col_start()` before the first column's content,
`pptx_col_break()` between the columns and `pptx_col_end()` after the
second column. Each returns the Markdown for that point, so use them in
inline code. They only do anything in PowerPoint output. In every other
format, including Word and HTML, they return nothing, and the content
runs down the page as normal.

## Usage

``` r
pptx_col_start(width = 50)

pptx_col_break(width = 50)

pptx_col_end()
```

## Arguments

- width:

  The column's width, as a percentage of the slide. In
  `pptx_col_start()` this is the first column; in `pptx_col_break()` the
  second. Defaults to 50.

## Value

In PowerPoint output, the Markdown that starts, divides or ends the
columns, marked to be written into the document as it is, so a chunk can
return it without `output: asis`. Otherwise `NULL`.

## See also

Other PowerPoint:
[`add_pptx_backgrounds_to_headers()`](https://wyuill.github.io/knittogether/reference/add_pptx_backgrounds_to_headers.md),
[`auto_slide_break()`](https://wyuill.github.io/knittogether/reference/auto_slide_break.md),
[`insert_slide_break()`](https://wyuill.github.io/knittogether/reference/insert_slide_break.md),
[`pptx_section_slide()`](https://wyuill.github.io/knittogether/reference/pptx_section_slide.md),
[`slide_break()`](https://wyuill.github.io/knittogether/reference/slide_break.md)

## Examples

``` r
# Outside a PowerPoint render these return NULL
pptx_col_start(width = 40)
pptx_col_break(width = 60)
pptx_col_end()
```
