# Break text into a new slide once, before a character limit

If `text` is longer than `limit` characters, adds one slide break at the
best place before the limit. It looks for these, in order, and breaks at
the last one of the first kind it finds:

1.  A heading that starts a slide (level 1 or 2 by default).

2.  Any other heading.

3.  The end of a sentence.

4.  A paragraph break.

5.  A space.

If there's none of these, it cuts at `limit`. A heading at the very
start of `text` is ignored, and a break never goes inside a code block.
[`auto_slide_break()`](https://wyuill.github.io/knittogether/reference/auto_slide_break.md)
repeats this until all the text fits.

## Usage

``` r
insert_slide_break(
  text,
  limit = 800,
  break_fun = slide_break,
  slide_levels = c(1, 2)
)
```

## Arguments

- text:

  A single string of Markdown.

- limit:

  Maximum number of characters before a break. Defaults to 800.

- break_fun:

  A function that returns the slide break. Defaults to
  [`slide_break()`](https://wyuill.github.io/knittogether/reference/slide_break.md).

- slide_levels:

  Heading levels that already start a new slide. Defaults to `c(1, 2)`.

## Value

`text`, with a slide break added if it was longer than `limit`. If
`break_fun()` returns `NULL`, as
[`slide_break()`](https://wyuill.github.io/knittogether/reference/slide_break.md)
does outside PowerPoint, `text` is returned unchanged.

## See also

Other PowerPoint:
[`add_pptx_backgrounds_to_headers()`](https://wyuill.github.io/knittogether/reference/add_pptx_backgrounds_to_headers.md),
[`auto_slide_break()`](https://wyuill.github.io/knittogether/reference/auto_slide_break.md),
[`pptx_col_start()`](https://wyuill.github.io/knittogether/reference/pptx_col_start.md),
[`pptx_section_slide()`](https://wyuill.github.io/knittogether/reference/pptx_section_slide.md),
[`slide_break()`](https://wyuill.github.io/knittogether/reference/slide_break.md)

## Examples

``` r
text <- paste(rep("A sentence of text.", 60), collapse = " ")
insert_slide_break(text, limit = 200, break_fun = function() "---")
#> [1] "A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text.\n\n---\n\nA sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text. A sentence of text."
```
