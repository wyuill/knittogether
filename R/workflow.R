#' Convert, clean and fill a document in one call
#'
#' @description
#' Runs [convert_markdown()], [clean_markdown()] and [replace_placeholders()] in turn. Each step reads the file the
#' step before it wrote, so if you give `clean_markdown()` a `markdown_output`, that's the file that gets filled.
#'
#' Give any argument the three functions take, by name, and it goes to whichever function has it (an argument such
#' as `placeholder_prefix` goes to both functions that use it). Anything you leave out uses that function's
#' default. An argument none of them recognises, or one without a name, is an error, so a typo is caught.
#'
#' The one exception is `clear_draft`, which defaults to `TRUE` here (it's `FALSE` in [clean_markdown()]). A
#' document coming back from a writer usually holds the draft blocks of the last round. Clearing them first checks
#' each one, and stops on a broken block (see `on_problem`) rather than filling around it.
#' [replace_placeholders()] would refresh intact blocks anyway, but without that check. Clearing a document that
#' has no draft blocks changes nothing, so the first round is unaffected.
#'
#' If `input_file` is a folder, the newest Word or PowerPoint file in it is used (see [latest_word_file()]).
#'
#' @section Round folders:
#' A round is one trip of the document to the writer and back: the file they return, and everything made from it.
#' `run_workflow()` keeps a copy of every stage of each round in a folder of its own, so you can see later what the
#' writer sent back and what each step made of it.
#'
#' Running `run_workflow()` again on the same returned file, for example after fixing your code, is the same round.
#' It refreshes that round's folder rather than starting a new one: each stage is made again, and the earlier
#' copies are removed first, so nothing out of date is checked. `report.csv` is kept and the run is added to it.
#' A returned file counts as the same if its content is identical, whatever it's called.
#'
#' By default the folder is `_rounds/<name>_<date>_<time>/` next to `markdown_file`, named after the time the
#' round started, and holds:
#'
#' * `01_returned.docx` (or `.pptx`): the writer's file,
#' * `02_converted.md`: the Markdown [convert_markdown()] wrote,
#' * `media/`: the images it saved,
#' * `03_cleaned.md`: the Markdown after [clean_markdown()],
#' * `04_filled.md` (or `.qmd`): the Markdown after [replace_placeholders()],
#' * `05_rendered.docx` (or another format): the rendered document, if `render` is given,
#' * `report.csv` and `report.html`: the [validation_report()] for the round (see `report`).
#'
#' The files `run_workflow()` writes outside the round folder are the same as without it, so a Quarto document
#' that includes `markdown_file` works as before. Quarto ignores folders whose names start with `_`, so the copies
#' aren't rendered as pages of a Quarto project. The copies include the writer's drafts and your R output, so if
#' your project uses git you may want to add `_rounds/` to `.gitignore`.
#'
#' @inheritParams convert_markdown
#' @inheritParams clean_markdown
#' @inheritParams replace_placeholders
#' @param ...
#'    Not used. Every argument of the three steps is named below, and a misspelt or unnamed argument given here is an
#'    error, so a typo is caught.
#' @param base_name Optional. When `input_file` is a folder, only consider files whose names start with this text.
#' @param rounds_dir
#'    Folder to keep round folders in. A relative path is taken from the folder of `markdown_file`. Defaults to
#'    `"_rounds"`. Use `NULL` to keep no copies.
#' @param round_name
#'    Name for this round's folder. Defaults to `NULL`, which names it after `markdown_file` and the time, for
#'    example `report_20261217_103000`. A folder with this name that already has files is refreshed, as for a
#'    round run again, with a warning if it held a different returned file. The report compares each round with the
#'    round that started before it, named or timed.
#' @param render
#'    Optional path to the Quarto document that includes the filled Markdown. If given, it's rendered with
#'    [quarto::quarto_render()] after filling, and the output is copied into the round folder as `05_rendered`. If
#'    Quarto isn't on PATH, the one that comes with RStudio or Positron is used.
#'    Rendering can be slow, so it's off by default (`NULL`). You can also render yourself and copy the output into
#'    the round folder.
#' @param report
#'    What [validation_report()] to make in the round folder at the end of the run: `"html"` (a CSV and an HTML
#'    table), `"csv"` (the CSV only) or `"none"`. Defaults to the option `knittogether.report`, or `"html"` if it
#'    isn't set. Needs a round folder, so nothing is made with `rounds_dir = NULL`.
#'
#' @examples
#' \dontrun{
#' run_workflow(
#'   input_file = "drafts",
#'   base_name = "report",
#'   markdown_file = "report.md",
#'   placeholder_prefix = "placeholder_",
#'   heading_offset = TRUE,
#'   code_content = placeholder_map(specs = list(plot))
#' )
#' }
#'
#' @return The filled Markdown, invisibly, as a character vector with one element per line.
#' @family workflow
#' @export
run_workflow <- function(
	...,
	input_file,
	markdown_file = "markdown_output.md",
	media_base_dir = ".",
	pandoc_args = NULL,
	pandoc_version = "default",
	track_changes = c("accept", "reject", "all"),
	verbose = FALSE,
	clean_citations = TRUE,
	criticmarkup = c("keep", "accept", "reject"),
	pptx_section_offset = FALSE,
	heading_offset = FALSE,
	clear_draft = TRUE,
	on_problem = c("error", "warn"),
	clear_placeholder_styling = TRUE,
	placeholder_prefix = "placeholder_",
	code_content = list(),
	draft_mode = TRUE,
	fence_style = c("highlight", "bold", "italic", "none"),
	validation_path = NULL,
	log_file = "report.csv",
	html_file = "report.html",
	markdown_output_ext = "md",
	markdown_output = NULL,
	base_name = NULL,
	rounds_dir = "_rounds",
	round_name = NULL,
	render = NULL,
	report = getOption("knittogether.report", "html")
) {
	report <- match.arg(report, c("html", "csv", "none"))
	# Only the arguments that were given are passed on, so a step's own default applies to the rest. They're named in
	# the signature so they show in help and autocomplete; anything else arrives in `...`.
	step_args <- unique(unlist(lapply(list(convert_markdown, clean_markdown, replace_placeholders), function(f) names(formals(f)))))
	env <- environment()
	given <- intersect(names(match.call(expand.dots = FALSE)), step_args)
	dots <- c(list(...), stats::setNames(lapply(given, function(n) get(n, envir = env)), given))
	# The arguments are passed on by name to three functions, so a misspelt one (heading_ofset = TRUE) would otherwise be
	# dropped without a word, and the run would quietly use the default
	arg_names <- names(dots) %||% rep("", length(dots))
	if (any(!nzchar(arg_names))) {
		cli::cli_abort("All arguments to {.fn run_workflow} must be named.", class = "knittogether_error")
	}
	known <- unlist(lapply(list(convert_markdown, clean_markdown, replace_placeholders), function(f) names(formals(f))))
	unknown <- setdiff(arg_names, known)
	if (length(unknown)) {
		cli::cli_abort(
			c(
				"Unrecognised argument{?s} to {.fn run_workflow}: {.arg {unknown}}.",
				"i" = "Check the spelling against {.fn convert_markdown}, {.fn clean_markdown} and {.fn replace_placeholders}."
			),
			class = "knittogether_error"
		)
	}

	# These lists are read with [[ ]], never $: $ matches a partial name, so replace_args$markdown_output would return
	# markdown_output_ext when only that was given
	convert_args <- .args_for(convert_markdown, dots)
	clean_args <- .args_for(clean_markdown, dots)
	replace_args <- .args_for(replace_placeholders, dots)
	# Unlike clean_markdown(), clear the last round's draft blocks unless told not to, so a broken block stops the run
	# before anything is filled around it
	clean_args$clear_draft <- clean_args[["clear_draft"]] %||% TRUE
	# Checked now rather than at step 3, so a mistake here stops the run before any file is written
	if (!is.null(replace_args[["code_content"]])) {
		.check_code_content(replace_args[["code_content"]])
	}

	# A folder as input means "the newest Word file in this folder", so the writer can save each version alongside
	input <- convert_args[["input_file"]]
	if (!is.null(input) && dir.exists(input)) {
		convert_args$input_file <- latest_word_file(input, base_name = base_name)
	}

	# The file each step writes, which is the file the next step reads
	markdown <- .arg_or_default(convert_args, "markdown_file", convert_markdown)
	cleaned <- clean_args[["markdown_output"]] %||% markdown
	filled <- .filled_path(cleaned, replace_args[["markdown_output"]], replace_args[["markdown_output_ext"]] %||% "md")

	# A copy of each stage goes into a folder for this round, so the stages can be compared later. With
	# rounds_dir = NULL, round is NULL and the .save_*() calls below do nothing.
	round <- if (!is.null(rounds_dir)) {
		.start_round(rounds_dir, round_name, markdown, convert_args[["input_file"]])
	}

	# Step 1: convert writes markdown, which the later steps then read
	convert_args$markdown_file <- markdown
	do.call(convert_markdown, convert_args)
	# A reused round folder is only cleared now, so a conversion that fails leaves its earlier copies as they were
	if (!is.null(round)) {
		.clear_round(round)
	}
	.save_stage(convert_args[["input_file"]], round, "returned")
	.save_stage(markdown, round, "converted")
	.save_media(.arg_or_default(convert_args, "media_base_dir", convert_markdown), round)

	# Step 2: clean reads that markdown; its output (if markdown_output is set) becomes the input to step 3
	clean_args$markdown_file <- markdown
	.quiet_overwrite(do.call(clean_markdown, clean_args))
	.save_stage(cleaned, round, "cleaned")

	# Step 3: replace reads the cleaned markdown
	replace_args$markdown_file <- cleaned
	output <- .quiet_overwrite(do.call(replace_placeholders, replace_args))
	.save_stage(filled, round, "filled")

	# Step 4 (optional): render the document that includes the filled markdown
	if (!is.null(render)) {
		.render_round(render, round)
	}

	# Step 5: check every placeholder through the stages of this round
	if (!is.null(round)) {
		cli::cli_inform(c("v" = "Saved a copy of each stage in {.file {round}}."), class = "knittogether_round")
	}
	if (!is.null(round) && !identical(report, "none")) {
		# The report reads the stage files with the same prefix they were filled with
		replace_arg <- function(name) eval(.arg_or_default(replace_args, name, replace_placeholders))
		validation_report(
			code_content = replace_arg("code_content"),
			round_dir = round,
			html_file = if (identical(report, "html")) "report.html",
			placeholder_prefix = replace_arg("placeholder_prefix")
		)
	}
	invisible(output)
}

#' Run a step without its warning about writing over `markdown_output` (internal)
#'
#' Each round writes the same files again, so the warning would come every time `run_workflow()` is rerun.
#' @keywords internal
#' @noRd
.quiet_overwrite <- function(expr) {
	withCallingHandlers(expr, knittogether_overwrite = function(w) invokeRestart("muffleWarning"))
}

#' The arguments in `dots` that `fun` takes (internal)
#' @keywords internal
#' @noRd
.args_for <- function(fun, dots) {
	dots[names(dots) %in% names(formals(fun))]
}

#' An argument's value if given, otherwise the function's default (internal)
#'
#' Not `%||%`, because `NULL` can be a value someone chose: `media_base_dir = NULL` means "don't save images".
#'
#' @keywords internal
#' @noRd
.arg_or_default <- function(args, name, fun) {
	if (name %in% names(args)) args[[name]] else formals(fun)[[name]]
}
