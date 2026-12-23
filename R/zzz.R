#' @noRd
#' @description At start-up, tells the user if no Pandoc new enough to convert PowerPoint was found.
.onAttach <- function(libname, pkgname) {
	pandoc_min_version <- .pandoc_min_version()

	resolved <- .resolve_pandoc("default")

	if (resolved$ver < pandoc_min_version) {
		pandoc_latest <- tryCatch(suppressWarnings(pandoc::pandoc_version("latest")), error = function(e) {
			numeric_version("0")
		})
		if (pandoc_latest < pandoc_min_version) {
			cli::cli_inform(
				c(
					"i" = "Converting PowerPoint files needs Pandoc {.val {as.character(pandoc_min_version)}} or later, which wasn't found. Word files are not affected.",
					">" = "To convert PowerPoint, install a newer Pandoc with {.run pandoc::pandoc_install()} and tell R to use it with {.run pandoc::pandoc_activate()}."
				),
				class = "packageStartupMessage"
			)
		} else {
			cli::cli_inform(
				c(
					"i" = "Converting PowerPoint files needs Pandoc {.val {as.character(pandoc_min_version)}} or later. The default Pandoc is older, but a newer one is installed. Word files are not affected.",
					">" = "To use the newer one, run {.run pandoc::pandoc_activate()}."
				),
				class = "packageStartupMessage"
			)
		}
	}
}
