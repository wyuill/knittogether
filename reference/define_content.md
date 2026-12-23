# Describe the content for one placeholder

Says what should go in place of a placeholder, and how. The code in
`content` isn't run yet.
[`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md)
writes it into the Markdown, and it runs when Quarto renders the
document. Collect everything you define with
[`placeholder_map()`](https://wyuill.github.io/knittogether/reference/placeholder_map.md).

## Usage

``` r
define_content(
  placeholder_id,
  output_mode = c("inline", "chunk", "asis"),
  content,
  chunk_options = list(),
  description = NULL
)
```

## Arguments

- placeholder_id:

  The part of the placeholder after the prefix. With the default prefix
  `"placeholder_"`, the ID `"plot"` fills `placeholder_plot`. Letters,
  numbers and underscores only, and not `start`, `end`, or starting with
  `start_` or `end_`, which are kept for draft fences such as
  `placeholder_start_plot`.

- output_mode:

  How the content goes in:

  - `"inline"` is for a value inside a sentence, heading or table cell.
    It writes inline R code, `` `r <content>` ``. Inline code has to fit
    on one line, so a [`{ }`](https://rdrr.io/r/base/Paren.html) block
    is written as `{ a; b }`. If your code can't be written on one line,
    or contains a backtick, you'll get an error. Work out the value
    first and pass that as `content` instead.

  - `"chunk"` is for plots, tables or anything longer. It writes a code
    chunk. The chunk is R unless you set `chunk_options$engine`. A chunk
    only runs if its placeholder is on a line of its own, not inside a
    sentence, heading or table cell.
    [`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md)
    warns you if it isn't.

  - `"asis"` writes text exactly as you give it. If `content` is a
    string, that string goes in. If it's code, the code itself goes in
    as text. It isn't run.

- content:

  The code to insert, for example `{ plot(mtcars$wt, mtcars$mpg) }` or
  `nrow(mtcars)`. You can also pass it in from a function, or with `!!`,
  for example inside [`lapply()`](https://rdrr.io/r/base/lapply.html).

- chunk_options:

  A named list of chunk options, used when `output_mode = "chunk"`. Any
  knitr option works, such as `echo = FALSE` or `fig.width = 7`. Three
  more options control how the chunk is written:

  - `engine`: the chunk language. Defaults to `"r"`.

  - `as_child`: if `TRUE`, write the chunk to its own file,
    `child_<id>.qmd`, and include that file instead.

  - `child_dir`: the folder for child files, relative to the Markdown
    file.

- description:

  Optional. A short description of the content. It's shown in the
  [`validation_report()`](https://wyuill.github.io/knittogether/reference/validation_report.md),
  which helps you check that the right output ended up in the right
  place.

## Value

A `content_spec` object, to pass to
[`placeholder_map()`](https://wyuill.github.io/knittogether/reference/placeholder_map.md).

## See also

Other content:
[`placeholder_map()`](https://wyuill.github.io/knittogether/reference/placeholder_map.md)

## Examples

``` r
plot <- define_content(
  placeholder_id = "plot",
  description = "Car weight against fuel economy",
  output_mode = "chunk",
  content = { plot(mtcars$wt, mtcars$mpg) },
  chunk_options = list(echo = FALSE, fig.width = 7)
)

total <- define_content(
  placeholder_id = "total",
  output_mode = "inline",
  content = nrow(mtcars)
)
```
