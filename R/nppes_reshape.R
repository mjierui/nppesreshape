# NPPES column names (V2 dissemination file) used by this package.
.base_cols <- c(
  npi               = "NPI",
  entity_type       = "Entity Type Code",
  org_name          = "Provider Organization Name (Legal Business Name)",
  last_name         = "Provider Last Name (Legal Name)",
  first_name        = "Provider First Name",
  middle_name       = "Provider Middle Name",
  practice_city     = "Provider Business Practice Location Address City Name",
  practice_state    = "Provider Business Practice Location Address State Name",
  practice_zip      = "Provider Business Practice Location Address Postal Code",
  deactivation_date = "NPI Deactivation Date"
)

.slot_cols <- function(i) c(
  taxonomy       = sprintf("Healthcare Provider Taxonomy Code_%d", i),
  license_number = sprintf("Provider License Number_%d", i),
  license_state  = sprintf("Provider License Number State Code_%d", i),
  primary        = sprintf("Healthcare Provider Primary Taxonomy Switch_%d", i)
)

# SQL quoting: identifiers in double quotes, literals in single quotes.
.qi <- function(x) paste0('"', gsub('"', '""', x, fixed = TRUE), '"')
.ql <- function(x) paste0("'", gsub("'", "''", x, fixed = TRUE), "'")

.read_csv_sql <- function(input) {
  sprintf("read_csv(%s, header = true, all_varchar = true, quote = '\"', escape = '\"', nullstr = ['', 'NA'])",
          .ql(normalizePath(input)))
}

aprn_taxonomy <- function() {
  data.frame(
    code = c("363L", "364S", "367500000X", "367A00000X"),
    match = c("prefix", "prefix", "exact", "exact"),
    role = c("Nurse practitioner", "Clinical nurse specialist",
             "Certified registered nurse anesthetist", "Certified nurse midwife"),
    stringsAsFactors = FALSE
  )
}

.aprn_condition <- function(col) {
  a <- aprn_taxonomy()
  parts <- ifelse(a$match == "prefix",
                  sprintf("%s LIKE %s", col, .ql(paste0(a$code, "%"))),
                  sprintf("%s = %s", col, .ql(a$code)))
  paste0("(", paste(parts, collapse = " OR "), ")")
}

nppes_reshape <- function(input, out_dir, memory_limit = "8GB", overwrite = FALSE,
                          quiet = FALSE) {
  stopifnot(is.character(input), length(input) == 1,
            is.character(out_dir), length(out_dir) == 1, nzchar(input), nzchar(out_dir))
  if (!file.exists(input)) stop("input file not found: ", input, call. = FALSE)
  say <- function(...) if (!quiet) message(...)

  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
  if (!dir.exists(out_dir)) stop("could not create out_dir: ", out_dir, call. = FALSE)
  out <- c(taxonomy_long = file.path(out_dir, "nppes_taxonomy_long.parquet"),
           providers     = file.path(out_dir, "nppes_providers.parquet"))
  if (!overwrite && any(file.exists(out))) {
    stop("output already exists (use overwrite = TRUE): ",
         paste(out[file.exists(out)], collapse = ", "), call. = FALSE)
  }

  # A file-backed work database in tempdir(), removed on exit, so large tables can
  # spill to disk instead of filling memory.
  work <- tempfile("nppesreshape_")
  dir.create(work)
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = file.path(work, "work.duckdb"))
  on.exit({
    DBI::dbDisconnect(con, shutdown = TRUE)
    unlink(work, recursive = TRUE, force = TRUE)
  }, add = TRUE)
  run <- function(sql) invisible(DBI::dbExecute(con, sql))
  run(sprintf("SET memory_limit = %s", .ql(memory_limit)))
  run("SET preserve_insertion_order = false")
  run(sprintf("SET temp_directory = %s", .ql(file.path(work, "spill"))))

  # Check the header before the long scan, so a wrong file fails in seconds.
  header <- DBI::dbGetQuery(con, sprintf("DESCRIBE SELECT * FROM %s", .read_csv_sql(input)))$column_name
  missing <- setdiff(.base_cols, header)
  if (length(missing)) {
    stop("not an NPPES dissemination file; missing columns: ",
         paste(missing, collapse = "; "), call. = FALSE)
  }
  slots <- Filter(function(i) all(.slot_cols(i) %in% header), 1:15)
  if (!length(slots)) stop("no complete taxonomy slot columns found", call. = FALSE)

  # One scan of the CSV into a narrow table; everything after reads this table.
  say("[1/3] reading the CSV once ...")
  slot_sel <- unlist(lapply(slots, function(i) {
    s <- .slot_cols(i)
    sprintf("%s AS %s", .qi(s), .qi(paste0(names(s), "_", i)))
  }))
  run(sprintf("CREATE TABLE narrow AS SELECT %s FROM %s",
              paste(c(sprintf("%s AS %s", .qi(.base_cols), names(.base_cols)), slot_sel),
                    collapse = ", "),
              .read_csv_sql(input)))

  # One SELECT per slot, stacked. A slot is kept whenever its taxonomy code is
  # present, even if the license fields are blank. (DuckDB's grouped UNPIVOT would
  # drop such slots, which are common in NPPES.)
  say("[2/3] reshaping taxonomy slots to long ...")
  arms <- vapply(slots, function(i) sprintf(
    "SELECT npi, %d AS slot, taxonomy_%d AS taxonomy, license_number_%d AS license_number,
            license_state_%d AS license_state, coalesce(primary_%d = 'Y', false) AS is_primary
     FROM narrow WHERE taxonomy_%d IS NOT NULL", i, i, i, i, i, i), character(1))
  run(sprintf("CREATE TABLE tax_long AS %s", paste(arms, collapse = "\nUNION ALL\n")))

  say("[3/3] building the provider table ...")
  run(sprintf("
    CREATE TABLE providers AS
    WITH aprn AS (SELECT DISTINCT npi FROM tax_long WHERE %s),
    p AS (
      SELECT n.npi, n.entity_type, n.org_name, n.first_name, n.middle_name, n.last_name,
             CASE WHEN regexp_matches(upper(trim(n.middle_name)), '^[A-Z]')
                  THEN substr(upper(trim(n.middle_name)), 1, 1) END AS middle_initial,
             n.practice_city, n.practice_state,
             CASE WHEN regexp_matches(n.practice_zip, '^[0-9]{5}')
                  THEN substr(n.practice_zip, 1, 5) END AS practice_zip5,
             n.deactivation_date,
             CASE WHEN n.entity_type = '1' AND n.first_name IS NOT NULL AND n.last_name IS NOT NULL
                  THEN upper(trim(n.first_name)) || '|' || upper(trim(n.last_name)) END AS name_key,
             a.npi IS NOT NULL AS is_aprn
      FROM narrow n LEFT JOIN aprn a USING (npi)
    )
    SELECT *,
           CASE WHEN name_key IS NOT NULL THEN count(*) OVER (PARTITION BY name_key) END AS n_same_name,
           CASE WHEN is_aprn AND name_key IS NOT NULL
                THEN sum(CASE WHEN is_aprn THEN 1 ELSE 0 END) OVER (PARTITION BY name_key) END AS n_same_name_aprn
    FROM p", .aprn_condition("taxonomy")))

  run(sprintf("COPY (SELECT * FROM tax_long ORDER BY npi, slot) TO %s (FORMAT PARQUET, COMPRESSION ZSTD)",
              .ql(out[["taxonomy_long"]])))
  run(sprintf("COPY (SELECT * FROM providers ORDER BY npi) TO %s (FORMAT PARQUET, COMPRESSION ZSTD)",
              .ql(out[["providers"]])))

  counts <- DBI::dbGetQuery(con, "
    SELECT (SELECT count(*) FROM narrow)                    AS providers,
           (SELECT count(*) FROM narrow WHERE entity_type = '1') AS individuals,
           (SELECT count(*) FROM tax_long)                  AS taxonomy_rows,
           (SELECT count(*) FROM providers WHERE is_aprn)   AS aprn_providers")
  counts[] <- lapply(counts, as.numeric)
  stopifnot("duplicate NPIs in the input" =
              DBI::dbGetQuery(con, "SELECT count(DISTINCT npi) AS n FROM narrow")$n == counts$providers)
  say(sprintf("done: %s providers (%s individuals), %s taxonomy rows, %s APRN providers",
              format(counts$providers, big.mark = ","), format(counts$individuals, big.mark = ","),
              format(counts$taxonomy_rows, big.mark = ","), format(counts$aprn_providers, big.mark = ",")))
  invisible(list(files = out, counts = counts))
}
