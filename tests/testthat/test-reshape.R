
reshape2t <- function(...) nppes_reshape(..., threads = 2)

run_fixture <- function() {
  out <- tempfile("out_")
  res <- reshape2t(make_fixture(fixture_rows), out, quiet = TRUE)
  con <- DBI::dbConnect(duckdb::duckdb(config = list(threads = "2")))
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  q <- function(f) DBI::dbGetQuery(con, sprintf("SELECT * FROM read_parquet('%s')", f))
  list(res = res, tax = q(res$files[["taxonomy_long"]]), prov = q(res$files[["providers"]]))
}
r <- run_fixture()

test_that("a slot with a taxonomy but blank license is kept", {
  s2 <- r$tax[r$tax$npi == "1000000001" & r$tax$slot == 2, ]
  expect_equal(nrow(s2), 1)
  expect_equal(s2$taxonomy, "163W00000X")
  expect_true(is.na(s2$license_number))
})

test_that("a slot with no taxonomy is dropped, and slots keep their numbers", {
  t3 <- r$tax[r$tax$npi == "1000000003", ]
  expect_equal(t3$slot, 3)
  expect_true(t3$is_primary)
  expect_equal(nrow(r$tax), 5)
})

test_that("is_primary is TRUE only for switch Y", {
  expect_equal(r$tax$is_primary[r$tax$npi == "1000000001"], c(TRUE, FALSE))
})

test_that("ZIP is cut to 5 digits and keeps leading zeros; short ZIPs become NA", {
  z <- setNames(r$prov$practice_zip5, r$prov$npi)
  expect_equal(unname(z[c("1000000001", "1000000002", "1000000004")]), c("04101", "02139", "99501"))
  expect_true(is.na(z[["1000000003"]]))
})

test_that("APRN flag, name key and name counts", {
  p <- r$prov[order(r$prov$npi), ]
  expect_equal(p$is_aprn, c(TRUE, FALSE, TRUE, FALSE))
  expect_equal(p$name_key[1:2], c("ANN|SMITH", "ANN|SMITH"))
  expect_true(is.na(p$name_key[4]))                    # organisations have no name key
  expect_equal(p$n_same_name[1:3], c(2, 2, 1))
  expect_equal(p$n_same_name_aprn[1], 1)               # the only APRN named Ann Smith
  expect_true(is.na(p$n_same_name_aprn[2]))            # not an APRN
})

test_that("middle initial is the first letter, or NA", {
  p <- r$prov[order(r$prov$npi), ]
  expect_equal(p$middle_initial[1], "B")
  expect_true(is.na(p$middle_initial[3]))
})

test_that("quoted commas and quotes survive", {
  expect_equal(r$prov$org_name[r$prov$npi == "1000000004"], "Clinic, \"North\" LLC")
  expect_equal(r$prov$last_name[r$prov$npi == "1000000003"], "O'Neil, Jr")
})

test_that("counts are returned", {
  expect_equal(r$res$counts$providers, 4)
  expect_equal(r$res$counts$individuals, 3)
  expect_equal(r$res$counts$taxonomy_rows, 5)
  expect_equal(r$res$counts$n_aprn, 2)
})

test_that("wrong file and existing output give clear errors", {
  bad <- tempfile(fileext = ".csv"); writeLines("a,b\n1,2", bad)
  expect_error(reshape2t(bad, tempfile(), quiet = TRUE), "missing columns")
  expect_error(reshape2t("no_such_file.csv", tempfile(), quiet = TRUE), "not found")
  expect_error(reshape2t(make_fixture(fixture_rows), "", quiet = TRUE))
  out <- dirname(r$res$files[[1]])
  expect_error(reshape2t(make_fixture(fixture_rows), out, quiet = TRUE), "already exists")
})

test_that("custom groups: prefix and exact codes, one flag and count each", {
  out <- tempfile("grp_")
  res <- reshape2t(make_fixture(fixture_rows), out, quiet = TRUE,
                       groups = list(rn = "163w", fnp = "363LF0000X", midwife = "367A00000X"))
  con <- DBI::dbConnect(duckdb::duckdb(config = list(threads = "2")))
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  p <- DBI::dbGetQuery(con, sprintf("SELECT * FROM read_parquet('%s') ORDER BY npi",
                                    res$files[["providers"]]))
  expect_false("is_aprn" %in% names(p))
  expect_equal(p$is_rn, c(TRUE, TRUE, FALSE, FALSE))        # lower-case code still matches
  expect_equal(p$is_fnp, c(TRUE, FALSE, FALSE, FALSE))
  expect_equal(p$is_midwife, c(FALSE, FALSE, TRUE, FALSE))
  expect_equal(p$n_same_name_rn[1:2], c(2, 2))             # both Ann Smiths are RNs
  expect_equal(p$n_same_name_fnp[1], 1)
  expect_equal(res$counts$n_midwife, 1)
})

test_that("no groups gives the core columns only", {
  res <- reshape2t(make_fixture(fixture_rows), tempfile("none_"), groups = list(), quiet = TRUE)
  con <- DBI::dbConnect(duckdb::duckdb(config = list(threads = "2")))
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))
  p <- DBI::dbGetQuery(con, sprintf("SELECT * FROM read_parquet('%s')", res$files[["providers"]]))
  expect_false(any(grepl("^is_|^n_same_name_", names(p))))
  expect_equal(nrow(p), 4)
})

test_that("bad groups give clear errors", {
  f <- make_fixture(fixture_rows)
  expect_error(reshape2t(f, tempfile(), groups = "363L", quiet = TRUE), "named list")
  expect_error(reshape2t(f, tempfile(), groups = list("363L"), quiet = TRUE), "name")
  expect_error(reshape2t(f, tempfile(), groups = list(`Bad Name` = "363L"), quiet = TRUE), "name")
  expect_error(reshape2t(f, tempfile(), groups = list(x = "363L'; DROP"), quiet = TRUE), "letters and digits")
  expect_error(reshape2t(f, tempfile(), groups = list(x = character()), quiet = TRUE), "letters and digits")
})

test_that("aprn_taxonomy returns four named codes", {
  codes <- aprn_taxonomy()
  expect_equal(length(codes), 4)
  expect_equal(codes[["nurse_practitioner"]], "363L")
})

test_that("bad threads values give a clear error", {
  f <- make_fixture(fixture_rows)
  for (bad in list(0, 1.5, "2", NA_real_, c(1, 2))) {
    expect_error(nppes_reshape(f, tempfile(), threads = bad, quiet = TRUE), "whole number")
  }
})

test_that("the bundled example file works", {
  csv <- system.file("extdata", "nppes_example.csv", package = "nppesreshape")
  res <- reshape2t(csv, tempfile("ex_"), quiet = TRUE)
  expect_equal(res$counts$providers, 4)
  expect_equal(res$counts$n_aprn, 2)
})
