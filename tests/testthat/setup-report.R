# run_workflow() makes a validation report at the end of each run. Writing its HTML version takes about a second, so
# the tests make the CSV only; the one test of the HTML report asks for it.
withr::local_options(knittogether.report = "csv", .local_envir = testthat::teardown_env())
