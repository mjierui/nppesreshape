# nppesreshape 0.2.0

* `groups` argument: flag and count any set of taxonomy codes, not only APRNs.
* `aprn_taxonomy()` now returns a named character vector instead of a data frame.
* In the returned `counts`, `aprn_providers` is now `n_aprn` (`n_<group>` in general).
* `threads` argument: limit how many CPU threads duckdb uses.
* A small made-up example file, `extdata/nppes_example.csv`.

# nppesreshape 0.1.0

* First version: `nppes_reshape()` and `aprn_taxonomy()`.
