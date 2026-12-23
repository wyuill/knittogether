# Check images and tables have alt text or captions

Scans Markdown or HTML for images and tables a screen reader user
couldn't make sense of:

- An image inside a figure needs a descriptive caption. Its alt text
  isn't checked, because the caption is what gets read out.

- An image outside a figure needs descriptive alt text. In Markdown this
  is the text in `![...]` or a `fig-alt` attribute.

- A table needs a descriptive caption: a Markdown `Table:` or `:`
  caption line before or after it, an HTML `<caption>` or an
  `aria-label`.

- `reactable` and `ggiraph` widgets need a descriptive caption or label.
  In rendered HTML that's a `<figure>` with a `<figcaption>`, a
  `<caption>` or an `aria-label`. In Markdown or Quarto source, where
  the widget is still code, a chunk that calls `reactable()` or
  `girafe()` needs a `fig-cap`, `fig-alt` or `tbl-cap` option.

Missing text, and text that says nothing about the content such as
"Figure 1" or "Img 4", are both reported.

Images and HTML are checked everywhere, including inside code chunks,
because code often writes them, for example an `<img>` tag in a raw HTML
block. Markdown tables and caption lines inside code chunks are ignored,
since they aren't rendered as tables.

## Usage

``` r
accessibility_scan(lines, output = NULL)
```

## Arguments

- lines:

  The text to check, Markdown or rendered HTML: a character vector with
  one line per element, a single string with line breaks, or an
  [`htmltools::HTML()`](https://rstudio.github.io/htmltools/reference/HTML.html)
  object.

- output:

  Optional. A path to save the results to as a CSV file. Defaults to
  `NULL`.

## Value

A data frame with one row per problem and columns `kind`, `line`, `src`,
`issue` and `snippet`.

## See also

Other checking:
[`check_drafts()`](https://wyuill.github.io/knittogether/reference/check_drafts.md),
[`diff_drafts()`](https://wyuill.github.io/knittogether/reference/diff_drafts.md),
[`validation_report()`](https://wyuill.github.io/knittogether/reference/validation_report.md)

## Examples

``` r
accessibility_scan(c("![](plot.png)", "", "![A line chart of rising costs](costs.png)"))
#>       kind line      src                  issue       snippet
#> 1 image-md    1 plot.png missing-or-generic-alt ![](plot.png)
```
