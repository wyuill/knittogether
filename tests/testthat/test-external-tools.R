test_that(".pandoc_version_at() reads the version of a real pandoc", {
	v <- .pandoc_version_at(pandoc_bin())
	expect_s3_class(v, "numeric_version")
	expect_gt(length(unlist(v)), 1L)
})

test_that(".pandoc_version_at() returns NULL for a missing binary", {
	expect_null(.pandoc_version_at(file.path(tempdir(), "no-such-pandoc-binary")))
})

test_that(".resolve_pandoc() runs the default pandoc, once its own version is checked", {
	local_mocked_bindings(
		pandoc_version = function(version) numeric_version("3.9"),
		pandoc_bin = function(version) "default-pandoc",
		.package = "pandoc"
	)
	local_mocked_bindings(.pandoc_version_at = function(bin) if (bin == "default-pandoc") numeric_version("3.9"))
	r <- .resolve_pandoc("default")
	expect_identical(r$ver, numeric_version("3.9"))
	expect_identical(r$binary, "default-pandoc")
})

test_that(".resolve_pandoc() doesn't run an older pandoc on PATH in place of the default one", {
	local_mocked_bindings(
		pandoc_version = function(version) numeric_version("3.9"),
		pandoc_bin = function(version) stop("not found"),
		.package = "pandoc"
	)
	# A stand-in pandoc on PATH, reporting an old version
	bin_dir <- withr::local_tempdir()
	fake <- file.path(bin_dir, if (.Platform$OS.type == "windows") "pandoc.exe" else "pandoc")
	file.create(fake)
	Sys.chmod(fake, "755")
	withr::local_path(bin_dir, action = "prefix")
	local_mocked_bindings(
		.pandoc_version_at = function(bin) numeric_version("2.19"),
		.bundled_pandoc_bins = function() character()
	)
	r <- .resolve_pandoc("default")
	expect_null(r$binary)
})

test_that(".resolve_pandoc() uses pandoc::pandoc_run() for an explicit version", {
	local_mocked_bindings(pandoc_version = function(version) numeric_version("3.9"), .package = "pandoc")
	r <- .resolve_pandoc("3.9")
	expect_null(r$binary)
})

test_that(".resolve_pandoc() falls back to a bundled pandoc when the default is missing", {
	p <- pandoc_bin()
	if (.pandoc_version_at(p) < .pandoc_min_version()) {
		testthat::skip("bundled pandoc is older than 3.8.3")
	}

	withr::local_envvar(RSTUDIO_PANDOC = dirname(p))
	local_mocked_bindings(pandoc_version = function(version) stop("not installed"), .package = "pandoc")

	r <- .resolve_pandoc("default")
	expect_identical(normalizePath(r$binary), normalizePath(p))
	expect_gte(r$ver, .pandoc_min_version())
})

test_that(".resolve_pandoc() never falls back for an explicit version", {
	withr::local_envvar(RSTUDIO_PANDOC = dirname(pandoc_bin()))
	local_mocked_bindings(pandoc_version = function(version) stop("not installed"), .package = "pandoc")

	r <- .resolve_pandoc("latest")
	expect_null(r$binary)
	expect_identical(r$ver, numeric_version("0"))
})

test_that(".bundled_pandoc_bins() copes with Quarto not being installed", {
	skip_if_not_installed("quarto")
	# quarto_path() returns NULL, not NA, when Quarto can't be found
	local_mocked_bindings(quarto_path = function(...) NULL, .package = "quarto")
	local_mocked_bindings(.quarto_install_bins = function() character())
	withr::local_envvar(RSTUDIO_PANDOC = "")
	expect_identical(.bundled_pandoc_bins(), character())
})

test_that(".bundled_pandoc_bins() finds Pandoc in an installed Quarto, in tools/ or tools/<architecture>/", {
	exe <- if (.Platform$OS.type == "windows") "pandoc.exe" else "pandoc"
	flat <- withr::local_tempdir()
	nested <- withr::local_tempdir()
	dir.create(file.path(flat, "tools"))
	dir.create(file.path(nested, "tools", "aarch64"), recursive = TRUE)
	file.create(file.path(flat, "tools", exe), file.path(nested, "tools", "aarch64", exe))

	skip_if_not_installed("quarto")
	local_mocked_bindings(quarto_path = function(...) NULL, .package = "quarto")
	local_mocked_bindings(.quarto_install_bins = function() c(flat, nested))
	withr::local_envvar(RSTUDIO_PANDOC = "")
	expect_identical(
		normalizePath(.bundled_pandoc_bins()),
		normalizePath(c(file.path(flat, "tools", exe), file.path(nested, "tools", "aarch64", exe)))
	)
})

# Version warning ----
test_that("convert_markdown() warns for pptx when no Pandoc meets 3.8.3", {
	tmp <- withr::local_tempdir()
	input <- file.path(tmp, "slides.pptx")
	output <- file.path(tmp, "slides.md")
	writeLines("dummy", input)

	local_mocked_bindings(
		pandoc_version = function(...) numeric_version("3.7.0"),
		pandoc_run = function(...) NULL,
		.package = "pandoc"
	)
	local_mocked_bindings(.bundled_pandoc_bins = function() character())

	expect_warning(
		convert_markdown(input_file = input, markdown_file = output, pandoc_version = "default"),
		"needs Pandoc"
	)
})

test_that("convert_markdown() does not warn when a bundled Pandoc meets 3.8.3", {
	tmp <- withr::local_tempdir()
	input <- file.path(tmp, "slides.pptx")
	output <- file.path(tmp, "slides.md")
	writeLines("dummy", input)

	local_mocked_bindings(pandoc_version = function(...) numeric_version("3.7.0"), .package = "pandoc")
	local_mocked_bindings(.resolve_pandoc = function(pandoc_version = "default") {
		list(ver = numeric_version("3.10"), binary = "bundled-pandoc")
	})
	local_mocked_bindings(system2 = function(...) 0L, .package = "base")

	expect_no_warning(convert_markdown(input_file = input, markdown_file = output, pandoc_version = "default"))
})

# Quarto ----
test_that(".quarto_bin() prefers the Quarto the quarto package finds, then an installed one", {
	skip_if_not_installed("quarto")
	exe <- if (.Platform$OS.type == "windows") "quarto.exe" else "quarto"
	installed <- withr::local_tempdir()
	file.create(file.path(installed, exe))
	local_mocked_bindings(.quarto_install_bins = function() installed)

	local_mocked_bindings(quarto_path = function(...) "/somewhere/quarto", .package = "quarto")
	expect_identical(.quarto_bin(), "/somewhere/quarto")

	local_mocked_bindings(quarto_path = function(...) NULL, .package = "quarto")
	expect_identical(normalizePath(.quarto_bin()), normalizePath(file.path(installed, exe)))

	local_mocked_bindings(.quarto_install_bins = function() character())
	expect_null(.quarto_bin())
})

test_that(".local_quarto_path() sets QUARTO_PATH only while it's needed", {
	skip_if_not_installed("quarto")
	withr::local_envvar(QUARTO_PATH = NA)
	local_mocked_bindings(quarto_path = function(...) NULL, .package = "quarto")
	local_mocked_bindings(.quarto_bin = function() "/installed/quarto")
	inside <- local({
		.local_quarto_path()
		Sys.getenv("QUARTO_PATH")
	})
	expect_identical(inside, "/installed/quarto")
	expect_identical(Sys.getenv("QUARTO_PATH", unset = NA), NA_character_)
})
