# nppesreshape

Turn the CMS NPPES provider file into analysis-ready tables in under a minute.

The [NPPES dissemination file](https://download.cms.gov/nppes/NPI_Files.html) lists every
US health care provider with an NPI: about 9.6 million rows and 330 columns (11.5 GB).
Each provider can have up to 15 taxonomies (specialties), each with a license number,
license state and "primary" switch, stored side by side as 60 numbered columns. Asking
"is this provider a nurse practitioner?" requires one to check 15 columns.

`nppesreshape` reshapes the file into two Parquet tables:

| File | One row per | Columns |
|---|---|---|
| `nppes_taxonomy_long.parquet` | NPI × filled taxonomy slot | `npi`, `slot`, `taxonomy`, `license_number`, `license_state`, `is_primary` |
| `nppes_providers.parquet` | NPI | entity type, names, middle initial, practice city/state, 5-digit ZIP, deactivation date, `name_key`, `n_same_name`, and per provider group: `is_<group>`, `n_same_name_<group>` |

## Install

```r
# install.packages("remotes")
remotes::install_github("mjierui/nppesreshape")
```

## Use

```r
library(nppesreshape)
res <- nppes_reshape("npidata_pfile_20260601-20260607.csv", "nppes_out")
res$counts
```

### Provider groups

By default the provider table flags advanced practice registered nurses (APRNs).
Define your own groups with taxonomy codes: a full 10-character code matches exactly,
a shorter one matches every code that starts with it.

```r
nppes_reshape("npidata.csv", "nppes_out",
              groups = list(aprn = aprn_taxonomy(),
                            physician = c("207", "208"),
                            pharmacist = "1835"))
```

Each group adds `is_<group>` (any slot has a taxonomy in the group) and
`n_same_name_<group>` (how many group members share the name). Use `groups = list()`
for none.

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

## A note on `UNPIVOT`

By default, DuckDB's grouped `UNPIVOT` drops a whole slot when any of its four columns is
blank. Blank license fields are common in NPPES: on the June 2026 file, the default drops
about 4.5 million of 12.0 million taxonomy rows (37%).

You don't need this package to avoid that. `UNPIVOT INCLUDE NULLS`, followed by
`WHERE taxonomy IS NOT NULL`, gives the same taxonomy rows. `nppesreshape` is a
convenience: one call that also builds the provider table, group flags and name counts.

## Definitions

- **APRN** (the default group): any taxonomy starting 363L (nurse practitioner) or 364S
  (clinical nurse specialist), or exactly 367500000X (CRNA) or 367A00000X (certified
  nurse midwife), in any slot. See `aprn_taxonomy()`.
- **name_key**: `"FIRST|LAST"`, upper-cased and trimmed, for individuals (entity type 1)
  only. `n_same_name` counts individuals with the same key; `n_same_name_<group>` counts
  group members with the same key (filled for group members only).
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
