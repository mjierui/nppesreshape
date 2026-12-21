\name{nppes_reshape}
\alias{nppes_reshape}
\title{Reshape the NPPES dissemination file into long Parquet tables}
\usage{
nppes_reshape(input, out_dir, groups = list(aprn = aprn_taxonomy()),
              memory_limit = "8GB", overwrite = FALSE, quiet = FALSE)
}
\arguments{
\item{input}{Path to the NPPES monthly dissemination CSV (\code{npidata_pfile_*.csv}), Version 2 layout.}
\item{out_dir}{Folder for the output files. Created if needed.}
\item{groups}{Named list of provider groups. Each element is a character vector of
taxonomy codes: a full 10-character code matches exactly, a shorter one matches every
code that starts with it. Names must be lower case (letters, digits, \code{_}). Each
group \code{g} adds the columns \code{is_g} and \code{n_same_name_g}. The default is one
group, \code{aprn}. Use \code{list()} for none.}
\item{memory_limit}{Memory cap passed to duckdb, e.g. \code{"8GB"}. Work beyond it spills to a temporary folder.}
\item{overwrite}{Replace existing output files? Default \code{FALSE}.}
\item{quiet}{Suppress progress messages.}
}
\value{
Invisibly, a list with \code{files} (the two output paths) and \code{counts}
(providers, individuals, taxonomy rows, and \code{n_g}: providers in each group \code{g}).
}
\description{
Writes two files to \code{out_dir}:
\describe{
\item{nppes_taxonomy_long.parquet}{One row per NPI and filled taxonomy slot:
\code{npi}, \code{slot} (1--15), \code{taxonomy}, \code{license_number},
\code{license_state}, \code{is_primary}. A slot is kept whenever its taxonomy code is
present, even when its license fields are blank.}
\item{nppes_providers.parquet}{One row per NPI: entity type, names, middle initial
(first letter A--Z, else \code{NA}), practice city and state, 5-digit practice ZIP,
deactivation date, \code{name_key} (\code{"FIRST|LAST"}, individuals only),
\code{n_same_name} (individuals sharing the name key), and for each group \code{g}
in \code{groups}: \code{is_g} (a taxonomy in the group in any slot) and
\code{n_same_name_g} (individuals in the group sharing the name key, filled for group
members only).}
}
Values are kept as text, exactly as written in the file.
}
\examples{
\dontrun{
res <- nppes_reshape("npidata_pfile_20260601-20260607.csv", "nppes_out")
res$counts

# APRNs plus physicians (taxonomy codes 207* and 208*)
nppes_reshape("npidata.csv", "nppes_out2",
              groups = list(aprn = aprn_taxonomy(), physician = c("207", "208")))
}
}
