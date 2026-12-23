# Write a heading with a background image

In PowerPoint output, returns a heading with a background image, for
section or title slides. In other formats it returns a plain heading, or
nothing if `include_html = FALSE`.

The image is looked up in `bg_dir` by file name without its extension:
the file named `bg` if you give it, otherwise one named after the
heading level (`level1.png` or `1.png`). Exactly one file must match.
Make the image the same size as your slides.

## Usage

``` r
pptx_section_slide(title, bg_dir, level = 1, bg = NULL, include_html = TRUE)
```

## Arguments

- title:

  The heading text.

- bg_dir:

  The folder that holds the background images.

- level:

  Heading level: 1 for `#`, 2 for `##` and so on. Defaults to 1.

- bg:

  Optional. The image's file name without the extension, for example
  `"blue"` for `blue.png`.

- include_html:

  Logical. If `FALSE`, write nothing when the output isn't PowerPoint.
  Defaults to `TRUE`.

## Value

The heading, marked to be written into the document as it is, so a chunk
can return it without `output: asis`. `NULL` if there's nothing to
write.

## See also

Other PowerPoint:
[`add_pptx_backgrounds_to_headers()`](https://wyuill.github.io/knittogether/reference/add_pptx_backgrounds_to_headers.md),
[`auto_slide_break()`](https://wyuill.github.io/knittogether/reference/auto_slide_break.md),
[`insert_slide_break()`](https://wyuill.github.io/knittogether/reference/insert_slide_break.md),
[`pptx_col_start()`](https://wyuill.github.io/knittogether/reference/pptx_col_start.md),
[`slide_break()`](https://wyuill.github.io/knittogether/reference/slide_break.md)

## Examples

``` r
if (FALSE) { # \dontrun{
pptx_section_slide("Results", bg_dir = "backgrounds", bg = "blue")
} # }
```
