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
  c(nurse_practitioner        = "363L",
    clinical_nurse_specialist = "364S",
    nurse_anesthetist         = "367500000X",
    nurse_midwife             = "367A00000X")
}

# A 10-character code (a full NPPES taxonomy code) matches exactly; a shorter one
# matches as a prefix.
.taxonomy_condition <- function(codes, col = "taxonomy") {
  parts <- ifelse(nchar(codes) >= 10,
                  sprintf("%s = %s", col, .ql(codes)),
                  sprintf("%s LIKE %s", col, .ql(paste0(codes, "%"))))
  paste0("(", paste(parts, collapse = " OR "), ")")
}

.check_groups <- function(groups) {
  if (!is.list(groups)) {
    stop("groups must be a named list of taxonomy codes, e.g. list(aprn = aprn_taxonomy()) ",
         "or list(physician = c('207', '208'))",
         call. = FALSE)
  }
  if (!length(groups)) return(groups)
  nm <- names(groups)
  if (is.null(nm) || any(!grepl("^[a-z][a-z0-9_]*$", nm)) || anyDuplicated(nm)) {
    stop("each group needs a unique lower-case name (letters, digits, _), e.g. list(aprn = ...)",
         call. = FALSE)
  }
  for (g in nm) {
    codes <- groups[[g]]
    if (!is.character(codes) || !length(codes) || anyNA(codes) ||
        any(!grepl("^[0-9A-Za-z]{1,10}$", codes))) {
      stop("group '", g, "' must be taxonomy codes or prefixes: letters and digits, 1 to 10 long",
           call. = FALSE)
    }
  }
  lapply(groups, toupper)   # NPPES writes taxonomy codes in upper case
}

nppes_reshape <- function(input, out_dir, groups = list(aprn = aprn_taxonomy()),
                          memory_limit = "8GB", threads = NULL,
                          overwrite = FALSE, quiet = FALSE) {
  stopifnot(is.character(input), length(input) == 1,
            is.character(out_dir), length(out_dir) == 1, nzchar(input), nzchar(out_dir))
  groups <- .check_groups(groups)
  if (!is.null(threads) &&
      (!is.numeric(threads) || length(threads) != 1 || is.na(threads) ||
       threads < 1 || threads != round(threads))) {
    stop("threads must be NULL (use every core) or one whole number, 1 or more", call. = FALSE)
  }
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

  # Spillover to disk
  work <- tempfile("nppesreshape_")
  dir.create(work)
  con <- DBI::dbConnect(duckdb::duckdb(), dbdir = file.path(work, "work.duckdb"))
  on.exit({
    DBI::dbDisconnect(con, shutdown = TRUE)
    unlink(work, recursive = TRUE, force = TRUE)
  }, add = TRUE)
  run <- function(sql) invisible(DBI::dbExecute(con, sql))
  run(sprintf("SET memory_limit = %s", .ql(memory_limit)))
  if (!is.null(threads)) run(sprintf("SET threads = %d", as.integer(threads)))
  run("SET preserve_insertion_order = false")
  run(sprintf("SET temp_directory = %s", .ql(file.path(work, "spill"))))

  # Check the header before a long scan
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

  # One SELECT per slot, all stacked onto one another. A slot is kept whenever its taxonomy code is
  # present, even if the license fields are blank. (DuckDB's grouped UNPIVOT would
  # drop such slots, which are common in NPPES.)
  say("[2/3] reshaping taxonomy slots to long ...")
  arms <- vapply(slots, function(i) sprintf(
    "SELECT npi, %d AS slot, taxonomy_%d AS taxonomy, license_number_%d AS license_number,
            license_state_%d AS license_state, coalesce(primary_%d = 'Y', false) AS is_primary
     FROM narrow WHERE taxonomy_%d IS NOT NULL", i, i, i, i, i, i), character(1))
  run(sprintf("CREATE TABLE tax_long AS %s", paste(arms, collapse = "\nUNION ALL\n")))

  say("[3/3] building the provider table ...")
  # One is_<group> flag per group (any slot with a matching taxonomy), and one
  # same-name count within each group, filled for members of that group only.
  flag_sql <- vapply(names(groups), function(g) sprintf(
    "n.npi IN (SELECT npi FROM tax_long WHERE %s) AS %s",
    .taxonomy_condition(groups[[g]]), .qi(paste0("is_", g))), character(1))
  count_sql <- vapply(names(groups), function(g) {
    flag <- .qi(paste0("is_", g))
    sprintf("CASE WHEN %s AND name_key IS NOT NULL
                  THEN sum(CASE WHEN %s THEN 1 ELSE 0 END) OVER (PARTITION BY name_key) END AS %s",
            flag, flag, .qi(paste0("n_same_name_", g)))
  }, character(1))
  run(sprintf("
    CREATE TABLE providers AS
    WITH p AS (
      SELECT n.npi, n.entity_type, n.org_name, n.first_name, n.middle_name, n.last_name,
             CASE WHEN regexp_matches(upper(trim(n.middle_name)), '^[A-Z]')
                  THEN substr(upper(trim(n.middle_name)), 1, 1) END AS middle_initial,
             n.practice_city, n.practice_state,
             CASE WHEN regexp_matches(n.practice_zip, '^[0-9]{5}')
                  THEN substr(n.practice_zip, 1, 5) END AS practice_zip5,
             n.deactivation_date,
             CASE WHEN n.entity_type = '1' AND n.first_name IS NOT NULL AND n.last_name IS NOT NULL
                  THEN upper(trim(n.first_name)) || '|' || upper(trim(n.last_name)) END AS name_key
             %s
      FROM narrow n
    )
    SELECT *,
           CASE WHEN name_key IS NOT NULL THEN count(*) OVER (PARTITION BY name_key) END AS n_same_name
           %s
    FROM p",
    paste0(", ", flag_sql, collapse = "\n             "),
    paste0(", ", count_sql, collapse = "\n           ")))

  run(sprintf("COPY (SELECT * FROM tax_long ORDER BY npi, slot) TO %s (FORMAT PARQUET, COMPRESSION ZSTD)",
              .ql(out[["taxonomy_long"]])))
  run(sprintf("COPY (SELECT * FROM providers ORDER BY npi) TO %s (FORMAT PARQUET, COMPRESSION ZSTD)",
              .ql(out[["providers"]])))

  group_counts <- vapply(names(groups), function(g) sprintf(
    ", (SELECT count(*) FROM providers WHERE %s) AS %s",
    .qi(paste0("is_", g)), .qi(paste0("n_", g))), character(1))
  counts <- DBI::dbGetQuery(con, sprintf("
    SELECT (SELECT count(*) FROM narrow)                    AS providers,
           (SELECT count(*) FROM narrow WHERE entity_type = '1') AS individuals,
           (SELECT count(*) FROM tax_long)                  AS taxonomy_rows
           %s", paste(group_counts, collapse = " ")))
  counts[] <- lapply(counts, as.numeric)
  stopifnot("duplicate NPIs in the input" =
              DBI::dbGetQuery(con, "SELECT count(DISTINCT npi) AS n FROM narrow")$n == counts$providers)
  fmt <- function(x) format(x, big.mark = ",")
  say(sprintf("done: %s providers (%s individuals), %s taxonomy rows%s",
              fmt(counts$providers), fmt(counts$individuals), fmt(counts$taxonomy_rows),
              paste0(vapply(names(groups), function(g)
                sprintf(", %s %s", fmt(counts[[paste0("n_", g)]]), g), character(1)), collapse = "")))
  invisible(list(files = out, counts = counts))
}
