\name{aprn_taxonomy}
\alias{aprn_taxonomy}
\title{Taxonomy codes treated as advanced practice registered nurse (APRN)}
\usage{
aprn_taxonomy()
}
\value{
A named character vector: \code{"363L"} nurse practitioner and \code{"364S"}
clinical nurse specialist (prefixes, matching every code that starts with them),
\code{"367500000X"} CRNA and \code{"367A00000X"} certified nurse midwife (full codes,
matched exactly).
}
\description{
The default \code{aprn} group in \code{\link{nppes_reshape}}. Combine it with your own
codes, e.g. \code{groups = list(np = aprn_taxonomy()[["nurse_practitioner"]])}.
}
\examples{
aprn_taxonomy()
}
