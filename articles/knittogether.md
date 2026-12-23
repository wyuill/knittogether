# Getting started with knittogether

This article follows one report from the first Word draft to the
finished output. It explains each step, then shows how to go back and
forth with a colleague who edits in Word.

## Three terms

**Placeholder.** Plain text in the Word document that marks where R
output should go, such as `placeholder_plot`. It has two parts: a prefix
that every placeholder shares (`placeholder_`) and an ID that says which
piece of content goes there (`plot`). The prefix is up to you. Set it
with `placeholder_prefix`, and it’s used exactly as you give it, so
`"xyz_"` gives `xyz_plot`. Pick one that won’t turn up by accident in
normal writing, and use the same one throughout. The same placeholder
can appear more than once if you need the same output in several places.

**Draft block.** While the report is still a draft, each piece of R
output sits between two fences that name its placeholder:
`placeholder_start_plot` before it and `placeholder_end_plot` after it.
A value inside a sentence, heading or table cell gets a block on one
line, so it doesn’t break what it sits in. A chunk gets a block over
several lines. The writer edits around the fences. When you bring the
document back in, knittogether swaps each block for its placeholder so
it can be filled again with fresh output. The fences are highlighted in
Word so they are easy to see; `replace_placeholders(fence_style = )`
changes that (see
[`vignette("office-styling")`](https://wyuill.github.io/knittogether/articles/office-styling.md)).

A writer can also type a placeholder as an empty pair of fences,
`placeholder_start_plot placeholder_end_plot`, and it’s filled just like
`placeholder_plot`. Because of this, IDs can’t be `start` or `end`, or
start with `start_` or `end_`.

**Round.** One trip of the document to the writer and back: the file
they return, and everything you make from it. If you run the steps again
on the same returned file, for example after fixing your code, that’s
still the same round.

## The first pass

Suppose a colleague sends you `draft.docx`. They’ve typed
`placeholder_plot` where a chart should go and `placeholder_total` where
a count of rows should go.

``` r

library(knittogether)
```

### 1. Convert

[`convert_markdown()`](https://wyuill.github.io/knittogether/reference/convert_markdown.md)
turns the Word file into Markdown. It keeps the headings, lists, tables,
footnotes and citations, and saves the images into a `media/` folder.

``` r

convert_markdown(
  input_file = "draft.docx",
  markdown_file = "draft.md",
  media_base_dir = "."
)
```

PowerPoint files work in much the same way. See
[`vignette("powerpoint")`](https://wyuill.github.io/knittogether/articles/powerpoint.md)
for the differences.

### 2. Clean

[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)
fixes things that Word leaves behind and Quarto doesn’t like.

``` r

clean_markdown(
  markdown_file = "draft.md",
  placeholder_prefix = "placeholder_",
  heading_offset = TRUE,
  clean_citations = TRUE
)
```

Here `heading_offset = TRUE` moves every heading down a level, because a
Word “Heading 1” would otherwise become the page title in HTML.
`clean_citations = TRUE` removes stray backslashes from citations. Pass
your `placeholder_prefix` so knittogether can tidy up any Word
formatting stuck to the placeholders.

### 3. Say what goes in each placeholder

[`define_content()`](https://wyuill.github.io/knittogether/reference/define_content.md)
describes one piece of content.
[`placeholder_map()`](https://wyuill.github.io/knittogether/reference/placeholder_map.md)
collects them all together.

``` r

plot <- define_content(
  placeholder_id = "plot",
  description = "Car weight against fuel economy",
  output_mode = "chunk",
  content = { plot(mtcars$wt, mtcars$mpg) },
  chunk_options = list(echo = FALSE, fig.width = 6)
)

total <- define_content(
  placeholder_id = "total",
  description = "Number of cars",
  output_mode = "inline",
  content = { nrow(mtcars) }
)

content <- placeholder_map(specs = list(plot, total))
```

`output_mode` decides how the content goes in:

- `"inline"` puts a value inside a sentence, heading or table cell, as
  inline R code.
- `"chunk"` puts a code chunk on its own line, for plots, tables or
  anything longer.
- `"asis"` pastes in text exactly as you give it.

The code in `content` isn’t run yet. It’s written into the Markdown and
runs when Quarto renders the document.

#### Where each kind of placeholder can go

An **inline** placeholder can go anywhere text can: in a sentence, a
heading or a table cell. Its code is written on one line, so a
[`{ }`](https://rdrr.io/r/base/Paren.html) block becomes `{ a; b }`. If
the code can’t be written on one line, or contains a backtick (as in
`` df$`my column` ``),
[`define_content()`](https://wyuill.github.io/knittogether/reference/define_content.md)
stops with an error. Keep inline content short: work out the value
beforehand, for example in a setup chunk, and pass just the name:

``` r

n_cars <- nrow(mtcars)
total <- define_content(placeholder_id = "total", output_mode = "inline", content = n_cars)
```

Take care with placeholders in tables. Pandoc writes a Word table as a
pipe table (`| a | b |`) when it can. Otherwise it writes a simple,
multiline or grid table, whose columns line up by spacing. Filling a
placeholder makes its cell longer, by the code and, in draft mode, both
fences. In a pipe table that doesn’t matter. In the other kinds the cell
can run past its column and break the table. If a table holds
placeholders, ask Pandoc for pipe tables when you convert:

``` r

convert_markdown(
  "draft.docx",
  markdown_file = "draft.md",
  pandoc_args = "--to=markdown-simple_tables-multiline_tables-grid_tables"
)
```

A table that can’t be a pipe table, for example one with lists or
several paragraphs in a cell, then comes out as HTML. Markdown inside an
HTML table isn’t read, so highlighted fences would show as
`[placeholder_start_x]{.mark}`. Keep placeholders out of those tables,
or simplify their cells in Word.

A **chunk** placeholder must be on a line of its own, with nothing else
on that line. knitr only runs a chunk that starts on a line of its own,
so a chunk placeholder inside a sentence, heading or table cell would
leave raw code in the report.
[`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md)
warns when this happens and names the line. Moving the chunk
automatically would split the writer’s sentence, or break the heading or
table, so fix it in the Word document instead: ask the writer to put
chunk placeholders in their own paragraph.

[`check_drafts()`](https://wyuill.github.io/knittogether/reference/check_drafts.md)
finds these before you fill anything, if you give it your content:

``` r

check_drafts("draft.md", code_content = content)
```

`description` is optional but worth adding. It goes into the validation
report (see step 4), which makes it much easier to check the right
output has landed in the right place.

For a plain value, you also have the option to skip
[`define_content()`](https://wyuill.github.io/knittogether/reference/define_content.md)
and pass it straight to the map:

``` r

content <- placeholder_map(specs = list(plot), scalars = list(total = 32))
```

For longer pieces of analysis, put the code in a separate Quarto file
and [include it](https://quarto.org/docs/authoring/includes.html) with
`output_mode = "asis"`, for example
`content = "{{< include child_plot.qmd >}}"`. Or let knittogether write
the file for you with `chunk_options = list(as_child = TRUE)`. A few
things help this go smoothly:

- Keep the main `.qmd`, the child files and the Markdown in the same
  folder, so relative paths work when you render.
- Leave the YAML header out of child files, so settings such as `format`
  don’t clash with the main document.
- Make sure any data the child file uses has been loaded before it runs.

### 4. Fill the placeholders

``` r

replace_placeholders(
  markdown_file = "draft.md",
  placeholder_prefix = "placeholder_",
  code_content = content,
  validation_path = "validation"
)
```

Each placeholder is swapped for its content. With `validation_path` set,
knittogether also writes a report of which placeholders it found and
filled, and whose code changed since the last run. If the reactable and
htmlwidgets packages are installed, you also get an HTML version that’s
easier to browse. Smaller, more specific placeholders give you a more
useful report.

To check that every image and table has alt text or a caption, pass the
Markdown to
[`accessibility_scan()`](https://wyuill.github.io/knittogether/reference/accessibility_scan.md):

``` r

accessibility_scan(readLines("draft.md"))
```

### 5. Render

Include the Markdown in a Quarto document and render it:

``` markdown
---
title: "My report"
format: docx
---

{{< include draft.md >}}
```

Rendering to Word gives your colleague a draft with the R output in
place. You can render the same file to HTML, PDF, PowerPoint or any
other Quarto format by changing `format`.

[`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md)
also returns the Markdown invisibly, so you can insert it into a Quarto
document directly instead of using an include.

Quarto can’t include a file that doesn’t exist yet, so the Markdown has
to be built before each render. In a Quarto project you can make this
happen automatically. Put the steps above in a script, say `build.R`,
and add this to `_quarto.yml`:

``` yaml
project:
  pre-render: Rscript build.R
```

## Going back and forth with Word

By default,
[`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md)
runs with `draft_mode = TRUE`. This is what makes the round trip work:
each piece of output (say a plot) sits in a draft block whose fences
name its placeholder.

When your colleague has edited the Word draft and sent it back:

1.  **Convert the new version.** If they save new copies into a folder,
    `latest_word_file("drafts")` finds the most recent one. Tracked
    changes are accepted by default. To review them first, see [Tracked
    changes and comments](#tracked-changes-and-comments) below.

2.  **Clean it with `clear_draft = TRUE`.** This turns each draft block
    back into its placeholder (for example removing the plot). Use the
    same `placeholder_prefix` you filled the draft with. If you don’t,
    the fences won’t be recognised and the draft content is left in
    place. If the writer has broken a block, for example by deleting a
    `placeholder_end_plot` fence,
    [`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)
    stops and names it, and writes nothing. See [If fences go
    missing](#if-fences-go-missing).

    ``` r

    clean_markdown(
      markdown_file = "draft.md",
      placeholder_prefix = "placeholder_",
      clear_draft = TRUE
    )
    ```

3.  **Fill the placeholders again** with
    [`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md).
    Your output is refreshed, not duplicated, so you can update the
    analysis at the same time.

[`run_workflow()`](https://wyuill.github.io/knittogether/reference/run_workflow.md)
does all three steps, keeps a copy of each, and checks every placeholder
at the end. See [Running every step at
once](#running-every-step-at-once).

Ask your colleague to leave the fences alone. Everything around and
between them is theirs to edit, but what’s between them is replaced next
round.
[`vignette("office-styling")`](https://wyuill.github.io/knittogether/articles/office-styling.md)
has ways to make the fences stand out, or protect them, in Word.

Drafts filled by knittogether 0.1, with `DRAFT_CONTENT_START` and
`DRAFT_CONTENT_END` lines and a marker inside, are converted as they’re
read, and the next fill writes the new fences. An old block whose marker
was deleted can’t be converted, so
[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)
stops and names its line for you to fix by hand.

### Seeing what the writer changed

[`diff_drafts()`](https://wyuill.github.io/knittogether/reference/diff_drafts.md)
compares two versions of the Markdown and shows the differences side by
side. Draft blocks are reduced to their placeholders in both, so only
the writer’s changes show, not your R output:

``` r

diff_drafts("draft_sent.md", "draft.md")
```

Pandoc wraps long lines, which can make a small edit look like a big
one. Converting with `pandoc_args = "--wrap=none"` keeps each paragraph
on one line and gives a cleaner comparison.

### Tracked changes and comments

By default
[`convert_markdown()`](https://wyuill.github.io/knittogether/reference/convert_markdown.md)
accepts every tracked change and drops comments, as if the writer had
pressed “Accept All”. To review them instead, use
`track_changes = "all"`. Changes and comments are kept in the Markdown
as
[CriticMarkup](https://fletcher.github.io/MultiMarkdown-6/syntax/critic.html):

``` r

convert_markdown("draft.docx", markdown_file = "draft.md", track_changes = "all")
```

``` markdown
The rate was {--high--}{++very high++} this year.
Another {==sentence==}{>>Bob: Check this source<<} here.
```

Quarto doesn’t natively support CriticMarkup, so resolve it before
rendering: edit the Markdown by hand, use an extension such as
[Critic-markup](https://github.com/mloubout/critic-markup) or accept or
reject everything that’s left with
[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md):

``` r

clean_markdown("draft.md", criticmarkup = "accept")
```

Use `track_changes = "reject"` to undo every change instead. This
approach, and the Lua filter that writes the CriticMarkup, come from the
[redoc](https://github.com/tribalxg/redoc) package by Noam Ross.

### If fences go missing

Each draft block needs both of its fences to be refreshed:
`placeholder_start_plot` and `placeholder_end_plot`. Writers can delete
or retype one by accident. Selecting a sentence and typing over it can
take a fence with it.

`clean_markdown(clear_draft = TRUE)` checks every block before clearing
any. If one is broken it stops, writes nothing, and names each problem
and the line it’s on.
[`check_drafts()`](https://wyuill.github.io/knittogether/reference/check_drafts.md)
gives the same list as a data frame, without cleaning:

``` r

check_drafts("draft.md")
```

| Problem | What to fix | With `clean_markdown(on_problem = "warn")` |
|----|----|----|
| `start-without-end` | Add the missing end fence after the output | Leaves this block, and everything after it, unchanged |
| `end-without-start` | Delete it, or add the missing start fence | Leaves the stray fence in the text |
| `nested-start` | Add the end fence that belongs to the first block | Leaves the block unchanged |
| `mismatched-end` | Correct the end fence so it names the same placeholder as the start, for example `placeholder_end_plot` | Leaves the block unchanged |
| `old-format` | A block from knittogether 0.1 with no placeholder to convert it with: replace its `DRAFT_CONTENT_START` and `DRAFT_CONTENT_END` with fences, or delete a stray `DRAFT_CONTENT_END` | Leaves it unchanged |
| `chunk-not-alone` (only with `check_drafts(code_content =)`) | Put the placeholder in a paragraph of its own | Not checked: the chunk is filled but won’t run |

You can make the fix in the Markdown, or in Word before converting
again. `on_problem = "warn"` clears what it can anyway, which is only
safe once you’ve seen what will be lost.

[`validation_report()`](https://wyuill.github.io/knittogether/reference/validation_report.md)
goes further: it compares the writer’s file with what you sent, so it
also finds placeholders that are missing altogether, moved or copied.
See [Checking every placeholder](#checking-every-placeholder).

How much you protect the fences in the first place depends on who you’re
working with.
[`vignette("office-styling")`](https://wyuill.github.io/knittogether/articles/office-styling.md)
compares the options, from a style that makes them stand out to locking
each output in Word.

## The final version

When everything is finalised, fill the placeholders one last time with
draft mode turned off:

``` r

replace_placeholders(
  markdown_file = "draft.md",
  placeholder_prefix = "placeholder_",
  code_content = content,
  draft_mode = FALSE
)
```

You can run this straight on the latest draft: any draft blocks are
removed first. The result has no placeholder names or fences left in it.

Only do this at the end. With `draft_mode = FALSE` there’s nothing left
to show where the output came from, so a document rendered this way
can’t be brought back in and refreshed.

## Keeping earlier versions

By default each step overwrites its file. To keep a history instead,
give
[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)
or
[`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md)
a `markdown_output`, and use
[`timestamped_path()`](https://wyuill.github.io/knittogether/reference/timestamped_path.md)
to add the date and time to the name:

``` r

replace_placeholders(
  markdown_file = "draft.md",
  placeholder_prefix = "placeholder_",
  code_content = content,
  markdown_output = timestamped_path("drafts/draft.md")
)
```

If you name a `markdown_output` that already exists, it’s written over
with a warning.

## Running every step at once

[`run_workflow()`](https://wyuill.github.io/knittogether/reference/run_workflow.md)
runs convert, clean and replace in one call. Give it any argument the
three functions take. Each step uses the previous step’s output. If you
give a folder as `input_file`, it uses the newest Word or PowerPoint
file in it, and `base_name` narrows the choice to files whose names
start with that text.

Unlike
[`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md),
it clears the last round’s draft blocks by default
(`clear_draft = TRUE`). A document with no draft blocks is left as it
is.

``` r

run_workflow(
  input_file = "drafts",
  base_name = "report",
  markdown_file = "report.md",
  placeholder_prefix = "placeholder_",
  heading_offset = TRUE,
  code_content = content,
  render = "report.qmd"
)
```

It also keeps a copy of every stage of the round in a folder of its own,
`_rounds/report_<date>_<time>/` next to `report.md`. Run it again on the
same returned file, for example after fixing your code, and it refreshes
that folder rather than starting a new round, so the next round’s report
still compares with what the writer was sent. The folder holds:

| File | What it is |
|----|----|
| `01_returned.docx` | The writer’s file |
| `02_converted.md` | After [`convert_markdown()`](https://wyuill.github.io/knittogether/reference/convert_markdown.md) |
| `media/` | The images it saved |
| `03_cleaned.md` | After [`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md) |
| `04_filled.md` | After [`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md) |
| `05_rendered.docx` | The rendered document, if you give `render` the Quarto document that includes `report.md`. Rendering can be slow, so it’s optional: you can also render yourself and copy the result into the folder. |
| `report.csv`, `report.html` | The [validation report](#checking-every-placeholder) for the round |

The files outside the round folder are the same as without it, so your
Quarto document’s `{{< include report.md >}}` keeps working. Quarto
ignores folders whose names start with `_`, so the copies aren’t
rendered as pages of a Quarto project. They include the writer’s drafts
and your output, so if your project uses git you’ll probably want
`_rounds/` in your `.gitignore`. Use `rounds_dir = NULL` to keep no
copies.

## Checking every placeholder

At the end of each round,
[`run_workflow()`](https://wyuill.github.io/knittogether/reference/run_workflow.md)
makes a report with one row for each placeholder and a column for each
stage:

| Stage | ✓ means |
|----|----|
| Code | The content is defined in `code_content` (⚠ if its code changed since the last report) |
| Returned | In the writer’s file, in an intact draft block, where it was in the last round |
| Cleaned | Turned back into a bare placeholder |
| Filled | Filled, in a draft block |
| Rendered | The rendered document has output for it, with no R error |

Each cell is ✓, ⚠ (worth a look), ✗ (a problem) or – (no file for that
stage), with a note saying why. The report compares the writer’s file
with the document you sent in the last round, so it finds:

- placeholders the writer deleted, with the text they used to sit
  between,
- placeholders that moved, were copied, or whose output was swapped with
  another’s,
- output the writer replaced in Word, such as a pasted-over chart,
- placeholders with no content defined, which would show as plain text,
  and content with no placeholder,
- broken draft blocks, and deletions still pending in tracked changes.

The table also shows each placeholder’s rendered value, its heading and
the text around it, so you can see at a glance that the right number is
in the right sentence.

Whether an output changed is told from a fingerprint: the image file for
a plot, the text for anything else. Image files can change when the plot
looks the same, for example on another computer or when Word compresses
pictures, so a changed output is only ever a ⚠.

A placeholder can be used more than once, for example a total quoted in
the summary and again in the results. The report matches each use with
the same use in the last round by the words right next to it, not by its
position in the document. If the writer deletes the second of three, the
second is reported missing, with the text it used to sit between, and
the other two are ✓.

A placeholder only counts as moved when the words right next to it
changed on both sides. An edit elsewhere in the sentence just shows up
in the text around it.

Two uses with the same words around them, such as the same phrase in two
table cells, can’t be told apart, so they’re matched in order. The
number reported missing is right, but the row may point at the wrong
one.

You can also run the report yourself on any round folder:

``` r

validation_report(content, round_dir = "_rounds/report_20261217_103000")
```

`report.csv` has one row per placeholder and stage, and each run is
added to it. `report.html` is a table of the latest run, coloured by
status. It needs the reactable and htmlwidgets packages.

## Related approaches

knittogether works whichever of you starts the document. The writer can
start in Word and add placeholders, or you can start in Quarto and send
a rendered draft to Word. It supports Word and PowerPoint, and it keeps
your code in your R scripts rather than in the document.

[redoc](https://github.com/tribalxg/redoc) takes a different approach.
The coder writes an R Markdown file and renders it to Word with
`redoc::redoc()`, which stores the original source and code inside the
`.docx`. After the writer has edited it, `redoc::dedoc()` turns the Word
file back into R Markdown, putting the code back where its output was.
redoc works with R Markdown and Word only. Its tracked-changes handling
and `redoc_diff()` inspired the matching features in knittogether. At
the time of writing, redoc’s last change was in September 2025.

## Where next

- [`vignette("extended-workflow")`](https://wyuill.github.io/knittogether/articles/extended-workflow.md)
  is a complete example you can copy and run.
- [`vignette("office-styling")`](https://wyuill.github.io/knittogether/articles/office-styling.md)
  covers setting up Word files so they convert cleanly.
- [`vignette("powerpoint")`](https://wyuill.github.io/knittogether/articles/powerpoint.md)
  covers slides.
- [`vignette("citations")`](https://wyuill.github.io/knittogether/articles/citations.md)
  covers keeping Zotero references working.
