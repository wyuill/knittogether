# .fingerprint() gives each block's output a hash, so a changed or swapped output can be noticed. The two PNGs in
# fixtures/ are committed files rather than plots drawn here, so their bytes don't depend on the graphics device.

fixture <- function(name) testthat::test_path("fixtures", name)

test_that("the same image gives the same hash, and a different image a different one", {
	dir <- withr::local_tempdir()
	file.copy(fixture("plot_a.png"), file.path(dir, "a.png"))
	file.copy(fixture("plot_a.png"), file.path(dir, "a_copy.png"))
	file.copy(fixture("plot_b.png"), file.path(dir, "b.png"))

	a <- .fingerprint("", "a.png", dir)
	expect_identical(a$note, "")
	expect_false(is.na(a$hash))
	expect_identical(.fingerprint("", "a_copy.png", dir)$hash, a$hash)
	expect_false(identical(.fingerprint("", "b.png", dir)$hash, a$hash))
})

test_that("an image is found in the round folder's media/ when its link points elsewhere", {
	dir <- withr::local_tempdir()
	dir.create(file.path(dir, "media"))
	file.copy(fixture("plot_a.png"), file.path(dir, "media", "image1.png"))
	fp <- .fingerprint("", "C:/somewhere/else/media/image1.png", dir)
	# An absolute path that doesn't exist isn't looked for elsewhere
	expect_true(is.na(fp$hash))
	fp <- .fingerprint("", "../../project/media/image1.png", dir)
	expect_false(is.na(fp$hash))
	expect_identical(fp$hash, rlang::hash_file(fixture("plot_a.png")))
})

test_that("a missing image gives NA and a note, not an error", {
	dir <- withr::local_tempdir()
	fp <- .fingerprint("", "media/missing.png", dir)
	expect_true(is.na(fp$hash))
	expect_match(fp$note, "image file not found: media/missing.png", fixed = TRUE)

	no_dir <- .fingerprint("", "media/missing.png", NULL)
	expect_true(is.na(no_dir$hash))
	expect_identical(no_dir$note, "image not checked")
})

test_that("text fingerprints ignore line wrapping and white space", {
	expect_identical(
		.fingerprint("The mean was\n  21.1 miles per gallon")$hash,
		.fingerprint("The mean was 21.1 miles\nper gallon")$hash
	)
	expect_false(identical(.fingerprint("21.1")$hash, .fingerprint("21.2")$hash))
})

test_that("a grid table reflowed by Pandoc gives the same fingerprint", {
	narrow <- c(
		"+--------+---------+",
		"| Car    | Miles   |",
		"|        | per     |",
		"|        | gallon  |",
		"+========+=========+",
		"| Mazda  | 21      |",
		"+--------+---------+"
	)
	wide <- c(
		"+--------+------------------+",
		"| Car    | Miles per gallon |",
		"+========+==================+",
		"| Mazda  | 21               |",
		"+--------+------------------+"
	)
	changed <- sub("21 ", "22 ", wide)
	expect_identical(.fingerprint(paste(narrow, collapse = "\n"))$hash, .fingerprint(paste(wide, collapse = "\n"))$hash)
	expect_false(identical(
		.fingerprint(paste(wide, collapse = "\n"))$hash,
		.fingerprint(paste(changed, collapse = "\n"))$hash
	))
})

test_that("a simple table written at another page width gives the same fingerprint", {
	# Pandoc writes most tables from Word this way, with rules as long as the page is wide
	at_width <- function(n) {
		rule <- strrep("-", n)
		c(rule, "  Car        mpg", paste(strrep("-", n %/% 2), strrep("-", n %/% 2)), "  Mazda      21.0", rule)
	}
	fp <- function(x) .fingerprint(paste(x, collapse = "\n"))$hash
	expect_identical(fp(at_width(40)), fp(at_width(60)))
	expect_false(identical(fp(at_width(40)), fp(sub("21.0", "22.8", at_width(40), fixed = TRUE))))
})

test_that(".parse_stage() fingerprints images in blocks, using base_dir", {
	dir <- withr::local_tempdir()
	dir.create(file.path(dir, "media"))
	file.copy(fixture("plot_a.png"), file.path(dir, "media", "image1.png"))
	lines <- c(
		"DRAFT_CONTENT_START",
		"[placeholder_plot]{custom-style=\"PlaceholderMarker\"}",
		"![A plot](media/image1.png)",
		"DRAFT_CONTENT_END",
		"",
		"DRAFT_CONTENT_START",
		"[placeholder_n]{custom-style=\"PlaceholderMarker\"}",
		"32",
		"DRAFT_CONTENT_END",
		"",
		"A bare placeholder_x."
	)
	res <- .parse_stage(lines, base_dir = dir)
	expect_identical(res$fingerprint[1], rlang::hash_file(fixture("plot_a.png")))
	expect_identical(res$fingerprint[2], .fingerprint("32")$hash)
	# A bare placeholder has no output, so no fingerprint and no note
	expect_true(is.na(res$fingerprint[3]))
	expect_identical(res$note[3], "")
})
