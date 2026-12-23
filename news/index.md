# Changelog

## knittogether 0.2.0

### Breaking changes

- **Fenced draft blocks:** Draft blocks now use named fences
  (`placeholder_start_plot ... placeholder_end_plot`) instead of
  `DRAFT_CONTENT_START`/`END` and styled `[placeholder_plot]` markers.
  Legacy blocks convert automatically on read if intact; broken or
  markerless old blocks will stop `clean_markdown(clear_draft = TRUE)`.
- **Removed styling & marker arguments:** Removed `marker_mode`,
  `placeholder_style_hidden`, `placeholder_style_visible`,
  `draft_mode_prefix`, `draft_mode_suffix`, `hide_markers_css()`, and
  `clear_placeholder_styling` (styling is now always stripped
  automatically). `PlaceholderMarker_example.docx` is replaced by
  `placeholder_styling_example.docx`.
- **Reserved IDs:** Placeholder IDs can no longer be `start` or `end`,
  or begin with `start_` or `end_`.
- **File & overwrite handling:** Replaced `output_file` and
  `output_file_ext` with `markdown_output` and `markdown_output_ext`.
  Removed `overwrite` across workflow functions; functions now warn when
  overwriting an explicit `markdown_output` path (use
  [`timestamped_path()`](https://wyuill.github.io/knittogether/reference/timestamped_path.md)
  to preserve versions).
- **Pipeline defaults:**
  [`run_workflow()`](https://wyuill.github.io/knittogether/reference/run_workflow.md)
  now defaults to `clear_draft = TRUE` and stops on broken draft blocks
  (`on_problem = "warn"` overrides this).
  [`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md)
  now defaults to `clean_citations = TRUE` and requires an explicit
  `markdown_file`.
- **Function signatures & pipes:**
  [`define_content()`](https://wyuill.github.io/knittogether/reference/define_content.md)
  drops `content_type` and moves `description` to the final argument.
  [`pptx_section_slide()`](https://wyuill.github.io/knittogether/reference/pptx_section_slide.md)
  and
  [`add_pptx_backgrounds_to_headers()`](https://wyuill.github.io/knittogether/reference/add_pptx_backgrounds_to_headers.md)
  now take required arguments first. Removed the `%>%` re-export in
  favor of base `|>`.
- **PowerPoint & split behavior:**
  [`slide_break()`](https://wyuill.github.io/knittogether/reference/slide_break.md)
  and column helpers now only emit output for PowerPoint.
  [`split_markdown()`](https://wyuill.github.io/knittogether/reference/split_markdown.md)
  now makes the first section a top-level landing page by default
  (`landing = "first"`) and always rewrites relative include paths.
- **Validation & error formats:** Validation outputs now default to
  `report.csv` and `report.html` using a stage-per-row schema. Errors
  now use
  [`cli::cli_abort()`](https://cli.r-lib.org/reference/cli_abort.html)
  with class `knittogether_error`.

### New features

- **Round tracking
  ([`run_workflow()`](https://wyuill.github.io/knittogether/reference/run_workflow.md)):**
  Saves every stage of a review cycle (input, converted, cleaned,
  filled, images, and rendered output) into
  `_rounds/<name>_<date>_<time>/`. Re-running on the same returned file
  refreshes that round’s folder.
- **End-to-end validation
  ([`validation_report()`](https://wyuill.github.io/knittogether/reference/validation_report.md)):**
  Tracks placeholders across stages, compares against the previous round
  to detect moved, swapped, missing, or overwritten outputs, and
  generates a fast `reactable`/`htmlwidgets` HTML report without
  requiring Quarto.
- **Tracked changes
  ([`convert_markdown()`](https://wyuill.github.io/knittogether/reference/convert_markdown.md)):**
  Added `track_changes` (`"accept"`, `"reject"`, or `"all"` to preserve
  changes and comments as CriticMarkup), paired with `criticmarkup`
  resolution in
  [`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md).
- **Draft auditing
  ([`check_drafts()`](https://wyuill.github.io/knittogether/reference/check_drafts.md)
  &
  [`diff_drafts()`](https://wyuill.github.io/knittogether/reference/diff_drafts.md)):**
  Added tools to validate draft fence integrity before cleaning and to
  diff writer edits while ignoring R-generated output.
- **Multi-page websites
  ([`split_markdown()`](https://wyuill.github.io/knittogether/reference/split_markdown.md)):**
  Enhanced with `setup` script injection, cross-page bookmark/heading
  link rewriting, footnote routing, and automatic cleanup of stale pages
  when headings change.
- **Visual & accessibility improvements:** Draft fences are now
  highlighted in Word by default (`fence_style = "highlight"`).
  [`accessibility_scan()`](https://wyuill.github.io/knittogether/reference/accessibility_scan.md)
  now checks `ggiraph` widgets and prints results visibly.
- **Lighter dependencies:** Lowered minimum R version to `4.1.0`,
  removed `dplyr` and `magrittr` from Imports, and moved `knitr` to
  Suggests.

### Bug fixes

- **Parsing & matching:** Exact regex matching for `placeholder_prefix`
  (e.g., `"ph."`), whole-word placeholder matching, safer bracket
  unescaping for citations, and proper handling of file paths with
  spaces or apostrophes.
- **Code & layout generation:** Fixed multi-value/quoted chunk options,
  multi-statement inline code, duplicate chunk labels, and inline
  placeholders inside headings or table cells.
- **Tool discovery & stability:** Improved auto-detection of Pandoc and
  Quarto bundled with RStudio/Positron, fixed
  [`auto_slide_break()`](https://wyuill.github.io/knittogether/reference/auto_slide_break.md)
  boundary detection, and prevented
  [`split_markdown()`](https://wyuill.github.io/knittogether/reference/split_markdown.md)
  from splitting on `#` comments inside code chunks.

## knittogether 0.1.5.2

### Breaking changes

- **Exact prefixes:** `placeholder_prefix` is now used verbatim (default
  `"placeholder_"` rather than `"placeholder_content"` with an appended
  underscore). Pass `placeholder_prefix = "placeholder_content_"` for
  previous behavior.

### Bug fixes & documentation

- Fixed package load error when Quarto is not installed.
- Rewrote README and vignettes around a single canonical terminology
  guide and fixed broken vignette examples.

## knittogether 0.1.5.1

### Bug fixes

- Removed [`stats::ave()`](https://rdrr.io/r/stats/ave.html) in
  [`split_markdown()`](https://wyuill.github.io/knittogether/reference/split_markdown.md)
  to clear `R CMD check` notes without changing output folder names.

## knittogether 0.1.5

### Breaking changes

- **Verb-noun function names:** Renamed `convert()`, `clean()`,
  [`split()`](https://rdrr.io/r/base/split.html), and
  [`replace()`](https://rdrr.io/r/base/replace.html) to
  [`convert_markdown()`](https://wyuill.github.io/knittogether/reference/convert_markdown.md),
  [`clean_markdown()`](https://wyuill.github.io/knittogether/reference/clean_markdown.md),
  [`split_markdown()`](https://wyuill.github.io/knittogether/reference/split_markdown.md),
  and
  [`replace_placeholders()`](https://wyuill.github.io/knittogether/reference/replace_placeholders.md).
- **Draft markers:** Changed default markers to `DRAFT_CONTENT_START`
  and `DRAFT_CONTENT_END` so Word does not convert `--` into en-dashes.
- **R version:** Bumped minimum R requirement to `4.4.0`.

### New features

- Added
  [`latest_word_file()`](https://wyuill.github.io/knittogether/reference/latest_word_file.md)
  and
  [`timestamped_path()`](https://wyuill.github.io/knittogether/reference/timestamped_path.md)
  helpers, plus `overwrite` and `output_file` controls across pipeline
  steps.
- Added automatic fallback to Pandoc `>= 3.8.3` bundled with RStudio,
  Positron, or Quarto.
- Allowed
  [`run_workflow()`](https://wyuill.github.io/knittogether/reference/run_workflow.md)
  to accept a directory as `input_file` and error on misspelled
  arguments.
- Updated `replace_placeholders(draft_mode = FALSE)` to strip prior
  draft markers for clean final renders.

### Bug fixes

- Fixed whole-word placeholder replacement, unique chunk labels for
  repeated placeholders, and
  [`is_pdf()`](https://wyuill.github.io/knittogether/reference/is_html.md)
  detection.
- Scoped heading offsets and slide breaks strictly to real Markdown
  headings outside code fences and YAML.
- Fixed
  [`split_markdown()`](https://wyuill.github.io/knittogether/reference/split_markdown.md)
  subfolder isolation and preserved pre-split preamble content.
