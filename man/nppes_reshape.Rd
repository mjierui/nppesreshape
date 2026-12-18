\name{nppes_reshape}
\alias{nppes_reshape}
\title{Reshape the NPPES dissemination file into long Parquet tables}
\usage{
nppes_reshape(input, out_dir, memory_limit = "8GB", overwrite = FALSE, quiet = FALSE)
}
\arguments{
\item{input}{Path to the NPPES monthly dissemination CSV (\code{npidata_pfile_*.csv}), Version 2 layout.}
\item{out_dir}{Folder for the output files. Created if needed.}
\item{memory_limit}{Memory cap passed to duckdb, e.g. \code{"8GB"}. Work beyond it spills to a temporary folder.}
\item{overwrite}{Replace existing output files? Default \code{FALSE}.}
\item{quiet}{Suppress progress messages.}
}
\value{
Invisibly, a list with \code{files} (the two output paths) and \code{counts}
(providers, individuals, taxonomy rows, APRN providers).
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
\code{is_aprn} (any APRN taxonomy in any slot; see \code{\link{aprn_taxonomy}}),
\code{n_same_name} (individuals sharing the name key) and \code{n_same_name_aprn}
(the same count among APRNs, for APRNs only).}
}
Values are kept as text, exactly as written in the file.
}
\examples{
\dontrun{
res <- nppes_reshape("npidata_pfile_20260601-20260607.csv", "nppes_out")
res$counts
}
}
