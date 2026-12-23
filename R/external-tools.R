# Finding the external programs knittogether runs: Pandoc, to convert Word and PowerPoint files, and Quarto, to
# render. Each is looked for where R can see it first, then where RStudio, Positron and Quarto are usually installed.

#' Minimum Pandoc version needed to convert .pptx files (internal)
#' @keywords internal
#' @noRd
.pandoc_min_version <- function() numeric_version("3.8.3")

#' The version of a Pandoc program (internal)
#'
#' @param bin Path to a pandoc executable.
#' @return A `numeric_version`, or `NULL` if the binary can't be run or reports no version.
#' @keywords internal
#' @noRd
.pandoc_version_at <- function(bin) {
	out <- tryCatch(suppressWarnings(system2(bin, "--version", stdout = TRUE, stderr = FALSE)), error = function(e) {
		character()
	})
	if (!length(out)) {
		return(NULL)
	}
	v <- regmatches(out[1], regexpr("[0-9]+(\\.[0-9]+)+", out[1]))
	if (length(v) != 1L) {
		return(NULL)
	}
	numeric_version(v)
}

#' Pandoc programs that come with RStudio, Positron or Quarto (internal)
#'
#' Checks, in order: the `RSTUDIO_PANDOC` folder, which RStudio and Positron set in their R sessions; the Quarto that
#' `quarto::quarto_path()` finds; and the usual places RStudio, Positron and Quarto are installed, so a Pandoc is
#' found from a plain R session or `Rscript` too, where neither is set.
#'
#' @return Character vector of existing pandoc executables, possibly empty.
#' @keywords internal
#' @noRd
.bundled_pandoc_bins <- function() {
	exe <- if (.Platform$OS.type == "windows") "pandoc.exe" else "pandoc"
	rstudio_pandoc <- Sys.getenv("RSTUDIO_PANDOC", unset = "")
	bins <- if (nzchar(rstudio_pandoc)) file.path(rstudio_pandoc, exe)

	quarto <- .quarto_on_path()
	quarto_bins <- c(if (!is.null(quarto)) dirname(quarto), .quarto_install_bins())
	# Quarto keeps Pandoc in bin/tools, or in bin/tools/<architecture> on macOS and Linux
	tools <- file.path(quarto_bins, "tools")
	bins <- c(bins, file.path(tools, exe), Sys.glob(file.path(tools, "*", exe)))
	unique(bins[file.exists(bins) & !dir.exists(bins)])
}

#' The Quarto that the quarto package finds itself, through `QUARTO_PATH` or PATH, or `NULL` (internal)
#' @keywords internal
#' @noRd
.quarto_on_path <- function() {
	if (!requireNamespace("quarto", quietly = TRUE)) {
		return(NULL)
	}
	qp <- tryCatch(quarto::quarto_path(), error = function(e) NULL)
	# quarto_path() returns NULL, not NA, when Quarto isn't installed
	if (length(qp) == 1L && !is.na(qp) && nzchar(qp)) qp else NULL
}

#' The Quarto program to use, or `NULL` if there's none (internal)
#'
#' The one the quarto package finds, or failing that, the first in the usual places RStudio, Positron and Quarto are
#' installed. Positron and RStudio each come with a Quarto, which isn't on PATH outside them.
#' @keywords internal
#' @noRd
.quarto_bin <- function() {
	quarto <- .quarto_on_path()
	if (!is.null(quarto)) {
		return(quarto)
	}
	exe <- if (.Platform$OS.type == "windows") "quarto.exe" else "quarto"
	installed <- file.path(.quarto_install_bins(), exe)
	installed <- installed[file.exists(installed)]
	if (length(installed)) installed[[1]] else NULL
}

#' Point the quarto package at the Quarto `.quarto_bin()` found, until `envir` ends (internal)
#'
#' The quarto package only looks at `QUARTO_PATH` and PATH, so outside RStudio and Positron it misses the Quarto
#' they come with. Nothing changes if it can find a Quarto itself, or if there's none to point it at.
#' @keywords internal
#' @noRd
.local_quarto_path <- function(envir = parent.frame()) {
	if (!is.null(.quarto_on_path())) {
		return(invisible(NULL))
	}
	quarto <- .quarto_bin()
	if (is.null(quarto)) {
		return(invisible(NULL))
	}
	Sys.setenv(QUARTO_PATH = quarto)
	# Unset again afterwards: it wasn't set before, or .quarto_on_path() would have found it
	do.call(on.exit, list(quote(Sys.unsetenv("QUARTO_PATH")), add = TRUE), envir = envir)
	invisible(quarto)
}

#' The `bin` folders of Quarto, wherever RStudio, Positron or Quarto itself is usually installed (internal)
#'
#' Kept apart from `.bundled_pandoc_bins()` so tests can pretend nothing is installed.
#'
#' @return Character vector of folders that exist, possibly empty.
#' @keywords internal
#' @noRd
.quarto_install_bins <- function() {
	if (.Platform$OS.type == "windows") {
		roots <- c(Sys.getenv("ProgramFiles"), file.path(Sys.getenv("LOCALAPPDATA"), "Programs"))
		roots <- roots[nzchar(roots)]
		dirs <- c(
			file.path(roots, "Positron", "resources", "app", "quarto", "bin"),
			file.path(roots, "RStudio", "resources", "app", "bin", "quarto", "bin"),
			file.path(roots, "Quarto", "bin")
		)
	} else {
		dirs <- c(
			"/Applications/Positron.app/Contents/Resources/app/quarto/bin",
			"/Applications/RStudio.app/Contents/Resources/app/quarto/bin",
			"/Applications/quarto/bin",
			"/usr/share/positron/resources/app/quarto/bin",
			"/usr/lib/rstudio/resources/app/bin/quarto/bin",
			"/opt/quarto/bin"
		)
	}
	dirs[dir.exists(dirs)]
}

#' Choose the Pandoc to use (internal)
#'
#' Shared by [convert_markdown()] and the package start-up check, so both agree on what counts as usable.
#' If `pandoc_version` is `"default"` and the default Pandoc is missing or older than 3.8.3, the first Pandoc from
#' `.bundled_pandoc_bins()` that meets the minimum is used. Other version selections never fall back.
#'
#' @param pandoc_version The version requested, as passed to `pandoc::pandoc_version()`.
#' @return A list with `ver` (the version that will be used, or `numeric_version("0")` if none found),
#'   `binary` (the Pandoc program to run, or `NULL` to use `pandoc::pandoc_run()`).
#' @keywords internal
#' @noRd
.resolve_pandoc <- function(pandoc_version = "default") {
	new_enough <- function(version) !is.null(version) && version >= .pandoc_min_version()
	# pandoc_version() warns when it finds no Pandoc. A missing Pandoc is reported by the callers, in their own words.
	version <- tryCatch(suppressWarnings(pandoc::pandoc_version(pandoc_version)), error = function(e) NULL)
	use_default <- identical(pandoc_version, "default")

	if (new_enough(version)) {
		if (!use_default) {
			return(list(ver = version, binary = NULL))
		}
		# pandoc::pandoc_run(version = "default") can fail to locate the binary even when pandoc_version() reports it,
		# so run a program directly. The one pandoc_bin() names comes first, then the one on PATH, which can be a
		# different, older Pandoc. Each one's own version is checked, so the program run is one that was checked.
		candidates <- c(tryCatch(pandoc::pandoc_bin("default"), error = function(e) NULL), Sys.which("pandoc"))
		for (bin in unique(unname(candidates[nzchar(candidates)]))) {
			found <- .pandoc_version_at(bin)
			if (new_enough(found)) {
				return(list(ver = found, binary = bin))
			}
		}
	}

	# Only "default" falls back: someone who asked for a particular version should get that one or an error
	for (bin in if (use_default) .bundled_pandoc_bins()) {
		bundled <- .pandoc_version_at(bin)
		if (new_enough(bundled)) {
			return(list(ver = bundled, binary = bin))
		}
	}

	list(ver = version %||% numeric_version("0"), binary = NULL)
}
