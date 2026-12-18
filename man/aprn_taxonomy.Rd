\name{aprn_taxonomy}
\alias{aprn_taxonomy}
\title{Taxonomy codes treated as advanced practice registered nurse (APRN)}
\usage{
aprn_taxonomy()
}
\value{
A data frame with columns \code{code}, \code{match} (\code{"prefix"} or
\code{"exact"}) and \code{role}. 363L* nurse practitioner, 364S* clinical nurse
specialist, 367500000X CRNA, 367A00000X certified nurse midwife.
}
\description{
The codes used to set \code{is_aprn} in \code{\link{nppes_reshape}}.
}
\examples{
aprn_taxonomy()
}
