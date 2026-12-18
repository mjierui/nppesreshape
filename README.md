# nppesreshape

Turn the CMS NPPES provider file into analysis-ready tables in under a minute.

The [NPPES dissemination file](https://download.cms.gov/nppes/NPI_Files.html) lists every
US health care provider with an NPI: about 9.6 million rows and 330 columns (11.5 GB).
Each provider can have up to 15 taxonomies (specialties), each with a license number,
license state and "primary" switch, stored side by side as 60 numbered columns. Asking
"is this provider a nurse practitioner?" means checking 15 columns.

`nppesreshape` reshapes the file into two Parquet tables:

| File | One row per | Columns |
|---|---|---|
| `nppes_taxonomy_long.parquet` | NPI × filled taxonomy slot | `npi`, `slot`, `taxonomy`, `license_number`, `license_state`, `is_primary` |
| `nppes_providers.parquet` | NPI | entity type, names, middle initial, practice city/state, 5-digit ZIP, deactivation date, `name_key`, `is_aprn`, `n_same_name`, `n_same_name_aprn` |

## Install

```r
# install.packages("remotes")
remotes::install_github("<user>/nppesreshape")
```

## Use

```r
library(nppesreshape)
res <- nppes_reshape("npidata_pfile_20260601-20260607.csv", "nppes_out")
res$counts
```

Then query the output with duckdb, arrow or dplyr, for example all nurse practitioners
licensed in Maine:

```r
library(duckdb)
con <- dbConnect(duckdb())
dbGetQuery(con, "
  SELECT DISTINCT npi FROM 'nppes_out/nppes_taxonomy_long.parquet'
  WHERE taxonomy LIKE '363L%' AND license_state = 'ME'")
```

On the June 2026 file (Apple laptop): 43 seconds, about 4 GB of memory at the default
`memory_limit = "8GB"`. Lower `memory_limit` on smaller machines; work beyond it spills
to a temporary folder.

## A pitfall this avoids

The natural one-line reshape, DuckDB's grouped `UNPIVOT`, drops a whole slot when any of
its four columns is blank. Blank license numbers are common in NPPES, so on the June 2026
file that silently loses 24,507 taxonomy rows, including APRN taxonomies for 96
providers. `nppesreshape` keeps a slot whenever its taxonomy code is present.

## Definitions

- **APRN**: any taxonomy starting 363L (nurse practitioner) or 364S (clinical nurse
  specialist), or exactly 367500000X (CRNA) or 367A00000X (certified nurse midwife), in
  any slot. See `aprn_taxonomy()`.
- **name_key**: `"FIRST|LAST"`, upper-cased and trimmed, for individuals (entity type 1)
  only. `n_same_name` counts individuals with the same key; `n_same_name_aprn` counts
  APRNs with the same key (filled for APRNs only).
- **ZIP**: the first 5 characters of the practice ZIP+4, when they are digits.
- Everything else is text exactly as written in the file.

## Limitations

- Built and tested for the Version 2 file layout (current since March 2026).
- Practice location only; mailing address and other-name fields are not carried over yet.

## How this was made

Written with the help of an AI coding assistant (Claude) and reviewed and tested by the
author against the full June 2026 NPPES file.

## Licence

MIT
