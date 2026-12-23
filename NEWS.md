# knittogether 0.2.0

## Breaking changes
* Draft blocks are now marked by fences that name their placeholder, `placeholder_start_plot ... placeholder_end_plot`, built from `placeholder_prefix`. They replace the `DRAFT_CONTENT_START` and `DRAFT_CONTENT_END` lines and the styled marker, `[placeholder_plot]{custom-style="PlaceholderMarker"}`, that went inside each block. A block can no longer lose its marker without anyone seeing, and a block whose end fence names another placeholder is caught (`"mismatched-end"`). A writer can type a placeholder as `placeholder_plot` as before, or as an empty pair of fences. Drafts filled by earlier versions are converted to the new fences as they're read, as long as they used the default `DRAFT_CONTENT_START` and `DRAFT_CONTENT_END`. An old block whose marker was deleted, or a stray `DRAFT_CONTENT_END`, can't be converted, so `clean_markdown(clear_draft = TRUE)` stops and names its line (`"old-format"`). With this change:
  * `replace_placeholders()` loses `marker_mode`, `placeholder_style_hidden` and `placeholder_style_visible`. `draft_mode = FALSE` now writes the content alone.
  * `replace_placeholders()`, `clean_markdown()`, `diff_drafts()` and `validation_report()` lose `draft_mode_prefix` and `draft_mode_suffix`.
  * `hide_markers_css()` is removed.
  * The example document `PlaceholderMarker_example.docx` is replaced by `placeholder_styling_example.docx`, which shows the ways writers can style placeholders and fences.
  * Placeholder IDs can't start with `start_` or `end_` (nor be `start` or `end`): `define_content()`, `placeholder_map()` and `replace_placeholders()` refuse them.
  * `clean_markdown()` now always removes Word styling from placeholders and fences, before it clears draft blocks, so formatting on a fence doesn't stay behind. Its `clear_placeholder_styling` argument is removed, and so is `run_workflow()`'s: `replace_placeholders()` removed the styling before filling anyway, so turning it off never reached the filled document. Drop the argument from your calls.
* `convert_markdown()`, `clean_markdown()` and `replace_placeholders()` no longer have an `overwrite` argument, and neither does `run_workflow()`. To keep earlier versions, give `markdown_output = timestamped_path(...)`. `clean_markdown()` and `replace_placeholders()` now warn when they write over a `markdown_output` that already exists (writing in place, the default, doesn't warn). `run_workflow()` always refreshes a round folder that already has files, clearing it only once the conversion has worked, so a failed conversion leaves the earlier copies as they were.
* `clean_markdown()` now has `clean_citations = TRUE` by default. Left escaped, a citation such as `\[@key\]` was read as text in brackets, so a numbered style rendered it as `[[1]]`.
* The draft fences `replace_placeholders()` writes are now highlighted in Word, so a writer can see where R output starts and ends. `fence_style` picks `"highlight"` (the default), `"bold"`, `"italic"` or `"none"`. `clean_markdown()` removes the styling again.
* `output_file` is now `markdown_output` in `clean_markdown()`, `replace_placeholders()` and `run_workflow()`, and `output_file_ext` is `markdown_output_ext`, so neither reads as the Quarto output. The old names are an error.
* `slide_break()`, `pptx_col_start()`, `pptx_col_break()` and `pptx_col_end()` now return output only in PowerPoint. In Word they previously wrote `---` (a horizontal rule) and `:::` lines. `insert_slide_break()` and `auto_slide_break()` now return the text unchanged when `break_fun()` returns `NULL`, rather than inserting blank lines that split paragraphs. All four, like `pptx_section_slide()`, now return their Markdown marked to be written as it is, so a chunk can return them without `output: asis`.
* `pptx_section_slide()` and `add_pptx_backgrounds_to_headers()` take their required arguments first: `pptx_section_slide(title, bg_dir, level = 1, bg = NULL, include_html = TRUE)` and `add_pptx_backgrounds_to_headers(text, bg, bg_dir, levels = 1, overwrite = TRUE)`. Calls that name their arguments are unaffected.
* The `%>%` re-export is removed. Use the base pipe `|>`, or load magrittr yourself.
* `clean_markdown()` no longer has a default for `markdown_file`.
* Errors are now raised with `cli::cli_abort()` and have the class `knittogether_error`. Their wording has changed, so code that matches error messages may need updating.
* `clean_markdown(clear_draft = TRUE)` now stops, writing nothing, when it finds a broken draft block (a start fence with no end, an end fence with no start, a nested start, or an end fence for another placeholder), and names each one by line. Clearing such a block could lose R output or the writer's text without a trace. New `on_problem = "warn"` warns instead, then clears the complete blocks and leaves each broken one as it is.
* The validation log written by `replace_placeholders(validation_path = )` is now a `validation_report()`, with different columns: one row per placeholder and stage, with a status and a note. Its files are now called `report.csv` and `report.html` by default, the same names `validation_report()` and `run_workflow()` use, rather than `quality_log.csv` and `validation.html`. An existing CSV with other columns is moved to `.bak` and a new one started, rather than having rows appended under the wrong header. The HTML version is written with reactable and htmlwidgets rather than rendered with Quarto, so it no longer needs Quarto and takes about a second instead of several. If it can't be written, that's a warning, because the Markdown has already been written.
* `run_workflow()` now clears the last round's draft blocks by default (`clear_draft = TRUE`), so a broken block stops the run before anything is filled around it. A document with no draft blocks is unaffected. `clean_markdown()` keeps its default of `FALSE`. Pass `clear_draft = FALSE` to `run_workflow()` for the old behaviour.
* In draft mode, an inline value's draft block is now written on one line (`placeholder_start_x <value> placeholder_end_x`) instead of four. Chunk blocks are unchanged.
* `define_content(output_mode = "inline")` errors on content that can't be written as one line of inline code, or that contains a backtick.
* `accessibility_scan()` now returns its results visibly, so they print at the console.
* `split_markdown()` now makes the first section a landing page by default (`landing = "first"`): it is written to the top of `output_dir` rather than to a folder of its own. Pass `landing = "none"` for the old layout.
* `split_markdown()` no longer has a `rewrite_includes` argument. Include paths are always rewritten for each page's folder when `qmd` is `"separate"` or `"embed"`: only relative paths are changed, so paths from the project root (starting `/`) were never affected, and turning the rewriting off only left broken includes.
* `define_content()` no longer has a `content_type` argument. It was stored but never used, so remove it from your calls. `description` is now the last argument rather than the first, so `define_content("plot", "chunk", ...)` gives the placeholder ID and output mode as you'd expect. If you passed arguments by position, name them or put them in the new order: `placeholder_id`, `output_mode`, `content`, `chunk_options`, `description`.

## New features
* `run_workflow()` keeps a copy of every stage of each run in a folder of its own, `_rounds/<name>_<date>_<time>/` next to the Markdown file: the writer's file, the converted, cleaned and filled Markdown, and the images. The files it writes elsewhere are unchanged. New `rounds_dir` (`NULL` keeps no copies) and `round_name` control where the copies go, and new `render` renders the Quarto document that includes the filled Markdown and keeps a copy of the output. Quarto ignores folders whose names start with `_`, so the copies aren't rendered as pages of a project. Each run ends with a `validation_report()` in the round folder (new `report` argument). A round is one trip of the document to the writer and back. Running `run_workflow()` again on the same returned file, for example after fixing your code, refreshes that round's folder rather than starting a new round, and the report compares with the round that started before it, named or timed, which is what the writer was sent.
* New `validation_report()` checks every placeholder through each stage of a round: still in an intact draft block in the writer's file, cleared, filled, and with output in the rendered document. It compares the writer's file with the previous round's render to find placeholders that are missing, moved, copied or swapped, or whose output was replaced in Word, and flags placeholders with no content defined and content with no placeholder. It writes a CSV, which keeps a history of runs, and an HTML table with each stage coloured by status. For a plot it shows the figure's caption, which Quarto writes under the image in Word.
* `convert_markdown()` gains `track_changes`. `"accept"` (the default, as before) applies every tracked change, `"reject"` undoes them, and `"all"` keeps changes and comments for review as CriticMarkup (`{++added++}`, `{--deleted--}`, `{==text==}{>>Author: comment<<}`). `clean_markdown()` gains `criticmarkup = "accept"` or `"reject"` to resolve them before rendering. The approach and Lua filter are adapted from the [redoc](https://github.com/tribalxg/redoc) package by Noam Ross.
* New `check_drafts()` reports draft blocks that `clean_markdown(clear_draft = TRUE)` can't restore: a start fence with no end, an end fence with no start, a nested start, or an end fence for another placeholder, and blocks from knittogether 0.1 that can't be converted. It reads draft blocks the same way as `clean_markdown()` and `validation_report()`, and reports each problem on the line where its block starts.
* New `diff_drafts()` shows what the writer changed between two drafts, with draft blocks reduced to their placeholders so R output doesn't show as a change. A broken draft block, which can't be reduced, is named by line in a warning, as `check_drafts()` would report it. It needs the diffobj package and is inspired by `redoc::redoc_diff()`.
* The package now needs R >= 4.1.0 rather than 4.4.0, no longer imports dplyr or magrittr, and no longer suggests readr or rmarkdown. It now suggests diffobj, for `diff_drafts()`, and htmlwidgets, for the HTML report. knitr moves from Imports to Suggests: Quarto loads it whenever it renders R code, and outside a render `is_pptx()` and the other format checks return `FALSE` without it.
* `replace_placeholders()` warns when a chunk placeholder shares its line with other text, for example inside a sentence, heading or table cell, because knitr wouldn't run the chunk. The warning names each line. `check_drafts(code_content =)` reports the same problem before you fill anything.
* `accessibility_scan()` checks ggiraph widgets as well as reactable, in rendered HTML (a caption, `aria-label` or captioned figure) and in Markdown or Quarto source (a `fig-cap`, `fig-alt` or `tbl-cap` chunk option on chunks that call `girafe()` or `reactable()`).
* `is_pdf()`, and so `output_type()`, recognise PDF made with Typst.
* `split_markdown()` can turn a filled Word report into a multi-page Quarto website. New `landing` chooses whether the first section is the landing page. New `setup` adds an R script or Quarto file to the top of every page, so each page has its data. Links to headings and bookmarks on other pages, such as Word cross-references, are pointed at those pages, and relative paths to images and linked files are rewritten for each page's folder. When a heading is renamed or removed, the files written for its old page are deleted on the next run. The pages made are listed per source file, so two reports split into the same folder don't remove each other's pages.
* `run_workflow()` lists every argument of the three steps in its signature, so they show in its help page and autocomplete. They are still passed only when given, and a misspelt or unnamed argument is still an error.
* In `validation_report()`, a placeholder the writer has just added is `ok` with a note, rather than `warn`. The HTML report now explains the statuses, stages and columns above the table.

## Bug fixes
* A `placeholder_prefix` with a regular-expression character in it, such as `"ph."`, is matched exactly. The `.` previously matched any character, so `phaplot` was taken for `ph.plot`.
* `replace_placeholders()` accepts an empty `code_content`, including its default and an empty `placeholder_map()`. It previously stopped with "must be a named list". `run_workflow()` checks `code_content` before converting anything, so a mistake there stops the run before any file is written.
* `clean_markdown()`, `check_drafts()` and `validation_report()` find placeholders as whole words, as `replace_placeholders()` already did, so a longer name such as `my_placeholder_x` is no longer taken for `placeholder_x`.
* `convert_markdown()` works when file or folder names contain spaces. Paths are now quoted for Pandoc.
* `replace_placeholders(log_file = NULL)` no longer errors when `validation_path` is set.
* `clean_markdown(clean_citations = TRUE)` only removes escapes from brackets that contain a citation. Previously it unescaped every `\]` in the document.
* `split_markdown()` no longer splits at `# comment` lines inside code chunks. Footnotes are moved to the page that refers to them, rather than all ending up on the last page. Heading attributes and Word bookmarks no longer appear in page titles or folder names. Include paths are rewritten relative to the source file, so they work when one `output_dir` is given and when the source file is in another folder. A heading such as "Methods 2" no longer gets the same folder as the second of two "Methods" headings, which made one page overwrite the other. Accented letters in headings are kept in folder names as plain letters: "Résumé" gives `resume` rather than `r-sum`.
* `define_content()` errors on a `placeholder_id` that could never be matched, such as one containing `-` or a space. `placeholder_map()` errors on partly named `scalars`, and on `scalars` names that could never be matched.
* `convert_markdown(verbose = TRUE)` reports where images were saved. It previously always printed an empty path.
* Chunk options with several values or with quotes, such as `fig.dim = c(6, 4)` or `fig.cap = 'He said "hi"'`, are written as valid R. They previously produced a chunk header knitr couldn't read.
* Inline content with several statements, such as `{ a <- nrow(mtcars); a * 2 }`, is written as valid one-line R. Statements were previously run together, giving a syntax error at render time.
* In draft mode, a placeholder in a heading or table cell no longer breaks it, whether it holds an inline value or asis text. Asis text whose placeholder is alone on its line still gets lines of its own.
* `accessibility_scan()` no longer reports list items starting with `+` as tables, accepts `fig-alt` as alt text, accepts a `Table:` or `:` caption before or after a table, fills in `src` for HTML images as it did for Markdown ones, and ignores Markdown tables in code chunks. Images and HTML are still checked inside code, because code often writes them.
* `clean_markdown(pptx_section_offset = TRUE)` is faster on long documents.
* Running `replace_placeholders()` again in draft mode, on a file that is already filled, refreshes the content. It previously filled the marker inside each old draft block, nesting a new block inside it. It reads old draft blocks the same way as `clean_markdown(clear_draft = TRUE)`.
* `add_pptx_backgrounds_to_headers()` keeps a line break at the end of `text`.
* `pptx_section_slide()` errors on a `level` that isn't a whole number from 1 to 6.
* The "No Pandoc version available" warning from the pandoc package no longer appears alongside knittogether's own message when no Pandoc is found.
* `convert_markdown()` and the start-up check find the Pandoc that comes with RStudio, Positron or Quarto where those are usually installed, so it's found from a plain R session or `Rscript`, not only inside RStudio or Positron. Newer Quarto releases keep Pandoc in an architecture folder (`bin/tools/aarch64/`) on macOS and Linux, which is now found too. `run_workflow(render =)` finds the Quarto that comes with RStudio or Positron in the same way, when the quarto package can't find one on PATH.
* `replace_placeholders()` warns, naming each line, when the file has a broken draft block from an earlier run, such as one missing its end fence. Such a block can't be cleared before filling, so it's left as it is, and the rest of the file is filled. `clean_markdown(clear_draft = TRUE)` already stops on these.
* `clean_markdown()` and `replace_placeholders()` no longer drop a blank line from the end of the file.
* `insert_slide_break()` and `auto_slide_break()` prefer the end of a sentence to a paragraph break, and a paragraph break to a space, as documented. They previously broke at whichever came last, usually a space. A sentence end must be followed by white space, so numbers such as `3.5` and URLs are no longer split, and a break never goes inside a code block.
* `pptx_section_slide()` uses the `bg` image when one is given, rather than erroring when an image named after the heading level is also in `bg_dir`.
* `pptx_section_slide()` and `add_pptx_backgrounds_to_headers()` work when the background image's path has an apostrophe in it. `add_pptx_backgrounds_to_headers()` names `bg` in its error when it is missing.
* `convert_markdown()` runs a Pandoc only after checking that program's own version. It previously checked the default Pandoc's version, then ran whichever `pandoc` was first on PATH, which could be an older one.
* The Pandoc version warning and start-up message are reworded, and say that only PowerPoint conversion needs Pandoc 3.8.3.

## Documentation
* DESCRIPTION has a fuller description, the GitHub URL and `BugReports`. All links point to `wyuill/knittogether`.
* The getting-started vignette covers tracked changes, `diff_drafts()`, what to do when fences go missing, where each kind of placeholder can go, how placeholders in tables can break a table and how to avoid it, and how knittogether compares with redoc. The README gains a "Related approaches" section.
* The office-styling vignette explains that fences are highlighted by default and how to change it with `fence_style`.
* The citations vignette says to turn on Better BibTeX's Citation Style Language setting, and to save the `.bib` file beside the Quarto document.
* The package logo is now an SVG.
* `split_markdown()` help is rewritten in plain language. `accessibility_scan()`, `check_drafts()` and `diff_drafts()` are grouped as checking functions.
* The extended-workflow vignette's child example now includes `child_example.qmd`. It previously wrote an R chunk that printed the include shortcode as text.

# knittogether 0.1.5.2

## Breaking changes
* `placeholder_prefix` is now used exactly as given, and the default is `"placeholder_"`. The placeholder is the prefix followed by the ID, with nothing added between them: `"placeholder_"` with the ID `plot` gives `placeholder_plot`, and `"xyz_"` gives `xyz_plot`. Previously an underscore was always added and the default was `"placeholder_content"`. To keep using `placeholder_content_plot`, pass `placeholder_prefix = "placeholder_content_"`. This affects `clean_markdown()`, `replace_placeholders()` and `run_workflow()`.

## Bug fixes
* The package no longer errors on load when Quarto isn't installed. `quarto::quarto_path()` returns `NULL` rather than `NA` in that case, which the Pandoc check didn't handle.
* The README flowchart now renders on the pkgdown site. pkgdown doesn't load Mermaid, so `pkgdown/extra.js` now does.

## Documentation
* Help pages are rewritten in plain language. Arguments shared by `clean_markdown()` and `replace_placeholders()` are documented once and inherited. Internal helpers no longer get help pages. Every exported function has a `@return`, and the content and PowerPoint helpers have examples that run.
* The pkgdown reference page is grouped into workflow, defining content, versions, PowerPoint, output format, and checking and long documents.
* The README and vignettes are rewritten in plainer language, and each topic is explained in one place. The README gives the pitch, installation and a short example. The getting-started vignette is now the one place that explains the terms (placeholder, marker, draft block), the round trip with Word, the final render and keeping versions. The other vignettes link to it instead of repeating it.
* Fixed errors in the vignettes: a broken include shortcode and links in getting started; example blocks in the extended-workflow and PowerPoint vignettes that knitr ran instead of displaying; `create_base_files()` failing because `render` had no default; and an include of `workflow/example.qmd`, a file that is never created.
* `run_workflow()` docs now say that unrecognised arguments are an error, not ignored.

# knittogether 0.1.5.1

## Bug fixes
* `split_markdown()` numbers repeated headings without `stats::ave()`, so `R CMD check` no longer gives a "no visible global function definition" NOTE. The output folder names are unchanged.

# knittogether 0.1.5

## Breaking changes
* Functions are renamed to a verb-noun pattern so they don't clash with functions in other packages. The old names are removed without deprecation:
  * `convert()` is now `convert_markdown()`
  * `clean()` is now `clean_markdown()`
  * `split()` is now `split_markdown()`
  * `replace()` is now `replace_placeholders()`
* Draft markers default to `DRAFT_CONTENT_START` and `DRAFT_CONTENT_END` instead of `--DRAFT_CONTENT--` and `--END_DRAFT_CONTENT--`, because Word turns `--` into a dash and the markers could not be found on re-import. Documents written with the old markers must have them replaced before running `clean_markdown()`. `draft_mode` still defaults to `TRUE`.
* The package now depends on R >= 4.4.0, so that `%||%` comes from base R. `tools` is now listed in Imports.

## New features
* `latest_word_file()` finds the most recently saved .docx or .pptx in a folder, optionally by base name, ignoring Word lock files. `timestamped_path()` adds a time stamp to an output name so it is never overwritten.
* `convert_markdown()`, `clean_markdown()` and `replace_placeholders()` take `overwrite`. With `overwrite = FALSE` they stop rather than write over an existing file. `clean_markdown()` and `replace_placeholders()` also take `output_file`, which writes the result somewhere else and leaves the input unchanged. The default still overwrites, so existing scripts behave as before.
* `run_workflow()` takes a folder as `input_file` and uses its newest Word or PowerPoint file, optionally restricted by `base_name`. Each step now reads the previous step's output, so `output_file` from `clean_markdown()` is what `replace_placeholders()` fills.
* `convert_markdown()` now defaults to `pandoc_version = "default"`. If the default Pandoc is missing or older than 3.8.3, a Pandoc bundled with RStudio/Positron or Quarto that meets 3.8.3 is used. Start-up checks use the same logic.
* `define_content()` works without `description` or `content_type`. A top-level `{ }` block is unwrapped so every value prints in a chunk. `content` can be passed through a function or injected with `!!`, for example inside `lapply()`.
* `replace_placeholders(draft_mode = FALSE)` now removes draft markers left by an earlier draft pass, so the output has none and the final render can run straight from the draft. Draft blocks with no placeholder marker are left alone.
* `run_workflow()` now errors on unrecognised or unnamed arguments. Previously a misspelt argument such as `heading_ofset = TRUE` was silently ignored.

## Bug fixes
* `auto_slide_break()` no longer loops forever when a section starts with a heading and is longer than `limit`. `insert_slide_break()` now ignores a heading at the very start of the text when choosing where to break.
* `replace_placeholders()` matches each placeholder as a whole word and handles longer slugs first, so `placeholder_content_plot` no longer overwrites part of `placeholder_content_plot_2`, or of a marker that has already been inserted.
* `replace_placeholders()` gives each copy of a chunk placeholder its own label (`plot`, `plot_2`, ...). Previously a placeholder used twice produced duplicate labels, which stops knitr.
* `as_child`, `child_dir` and `engine` are no longer written into chunk headers. Inline and child chunks now share one header builder.
* `clean_markdown(clear_placeholder_styling = TRUE)` (the default) now only unwraps spans that contain a placeholder token. It previously collapsed all whitespace on every line, which flattened nested lists, code and grid tables and removed hard line breaks, and it deleted every `{custom-style="..."}` attribute in the document.
* Heading offsets, PowerPoint section offsets, slide-break and background-header processing now only treat real Markdown headings as headings (a space after the `#`s, outside fenced code and YAML). Previously `#| echo: false` and `# comment` lines inside code chunks could be edited.
* `is_pdf()` now detects PDF output (it always returned `FALSE`).
* `hide_markers_css()` targets `data-custom-style`, the attribute Pandoc writes to HTML, so hidden markers are actually hidden.
* `clean_markdown()` removes Word formatting (superscript, subscript, bold, italic) that sits tight against a placeholder, so the formatting is no longer wrapped round the code output.
* `clean_markdown()` also removes the U+27E6 / U+27E7 brackets the example template puts around placeholders, and the superscript and subscript formatting those placeholders carry in Word. A test runs the example docx through convert and clean.
* `clean_markdown()` no longer errors on documents without the example template's bracket characters. The patterns used `\x{...}` escapes that PCRE rejects in non-UTF-8 text.
* `split_markdown()` gives each section its own subfolder when one `output_dir` is supplied, so sections no longer overwrite one `output.md`. Repeated headings get `-2`, `-3`, ... folder names. Content before the first split point is saved to `split_preamble.md` instead of being dropped. Titles containing quotes or backslashes are escaped in the YAML header.

## Documentation
* The README has a quick start following the workflow poster (writer adds placeholders, coder fills them from R, writer edits, coder re-imports, final render), with the terms placeholder, marker and draft block.
* `replace_placeholders()` docs now state that `marker_mode = "off"` writes no marker and that content inserted this way can't be refreshed on re-import. The extended-workflow vignette shows the `pre-render` step that builds the markdown before each Quarto render.
* `clean_markdown(clear_draft = TRUE)` needs the same `placeholder_prefix` used to fill the draft. Documented in the README and extended workflow vignette.
