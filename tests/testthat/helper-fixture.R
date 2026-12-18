# Build a small made-up NPPES file with the real column names. No real providers.
make_fixture <- function(rows, path = tempfile(fileext = ".csv")) {
  base <- nppesreshape:::.base_cols
  slot_names <- unlist(lapply(1:15, nppesreshape:::.slot_cols))
  cols <- c(base, "Some Other Column", slot_names)
  df <- as.data.frame(matrix(NA_character_, nrow = length(rows), ncol = length(cols)),
                      stringsAsFactors = FALSE)
  names(df) <- cols
  for (r in seq_along(rows)) {
    for (k in names(rows[[r]])) {
      col <- if (k %in% names(base)) base[[k]] else k
      df[r, col] <- rows[[r]][[k]]
    }
  }
  utils::write.csv(df, path, row.names = FALSE, na = "")
  path
}

slot <- function(i, taxonomy = NA, license = NA, state = NA, primary = NA) {
  s <- nppesreshape:::.slot_cols(i)
  stats::setNames(list(taxonomy, license, state, primary), s)
}

fixture_rows <- list(
  # NP: slot 1 NP with a license; slot 2 RN taxonomy with a BLANK license (must be kept)
  c(list(npi = "1000000001", entity_type = "1", first_name = "Ann", middle_name = "b.",
         last_name = "Smith", practice_city = "PORTLAND", practice_state = "ME",
         practice_zip = "041011234"),
    slot(1, "363LF0000X", "CNP123", "ME", "Y"), slot(2, "163W00000X", NA, "ME", "N")),
  # same first+last name as row 1, not an APRN; ZIP with a leading zero
  c(list(npi = "1000000002", entity_type = "1", first_name = "ann ", last_name = "SMITH",
         practice_city = "BOSTON", practice_state = "MA", practice_zip = "021390000"),
    slot(1, "163W00000X", "RN9", "MA", "Y")),
  # primary taxonomy in slot 3 only; slot 4 has a license but no taxonomy (dropped)
  c(list(npi = "1000000003", entity_type = "1", first_name = "Bo", middle_name = "-",
         last_name = "O'Neil, Jr", practice_zip = "123"),
    slot(3, "367A00000X", "M1", "NY", "Y"), slot(4, NA, "X1", "NY", NA)),
  # organisation
  c(list(npi = "1000000004", entity_type = "2",
         org_name = "Clinic, \"North\" LLC", practice_zip = "99501"),
    slot(1, "261QP2300X", NA, NA, "Y"))
)
