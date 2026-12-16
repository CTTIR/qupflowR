# qupflowR <picture class="cttir-readme-logo"><source class="cttir-logo-dark-source" media="(prefers-color-scheme: dark)" srcset="man/figures/logo-with-name-dark.png" /><img src="man/figures/logo-with-name.png" align="right" alt="qupflowR logo" width="120" height="139" /></picture>


Zenodo DOI reserved for the release: `10.5281/zenodo.24426390` (not yet published).


[![R-CMD-check](https://github.com/CTTIR/qupflowR/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/CTTIR/qupflowR/actions/workflows/R-CMD-check.yaml)

[CTTIR](https://cttir.github.io/website/) · [Hyperspectral imaging](https://cttir.github.io/website/projects/hsi-tissue-characterization/) · [hyperloom](https://github.com/CTTIR/hyperloom)

Experimental R foundations for a planned QuPath interface. This first source
milestone contains classified conditions and bilingual messages, protocol JSON
helpers, a JSON Schema subset validator, synthetic contract fixtures and
`qp_run_external()`, a pinned external-method execution boundary.

The live Java bridge, interactive application, project editing, queued jobs and
shareable workflow engine are not included in this milestone. The protocol
schemas describe future interfaces; their presence does not implement them.
No release or CRAN acceptance is claimed.

## Quickstart

Encode two synthetic object identifiers in JSON and inspect how R represents
finite, missing and infinite measurements.

```r
library(qupflowR)
payload <- list(image_id = qp_scalar("synthetic-image"), object_ids = c("1", "2"))
json <- qp_json_encode(payload)
qp_json_decode(json)$object_ids
#> [1] "1" "2"
qp_value_state(c(1.5, NA_real_, NaN, Inf, -Inf))
#> [1] "finite"  "missing" "nan"     "pos_inf" "neg_inf"
```

Use `qp_scalar()` for scalar JSON values. Unmarked vectors remain arrays,
even with one element. Identifiers remain character values. The example runs
locally in R and leaves existing QuPath projects untouched.

## Guides

| Guide | What you will learn |
|:--|:--|
| [Local protocol and masks](https://github.com/CTTIR/qupflowR/blob/main/vignettes/qupflowR.Rmd) | Rotate a labelled mask, recover the original grid and reject a stale frame or altered padding. |
| [Recorded replay](https://github.com/CTTIR/hypervideoR/blob/main/vignettes/recorded-replay.Rmd) | Identify the original spectral frame and grid before exchanging a mask. |

## Installation and requirements

R >= 4.5.0 is declared. Local R package checks, isolated Linux external-method
tests and the cross-platform hosted CI matrix are separate qualifications.
Java and QuPath are not needed to install or load these foundations. Optional
packages listed in Suggests support tests or planned features and are loaded
only where used. No runtime or model is downloaded automatically.

Install the development package and its vignette from GitHub:

```r
install.packages("remotes")
remotes::install_github("CTTIR/qupflowR", build_vignettes = TRUE)
```

From a checked-out source tree, use `R CMD build .`, then
`R CMD INSTALL qupflowR_0.1.0.tar.gz`.

## Documentation and support

The [getting-started vignette](https://github.com/CTTIR/qupflowR/blob/main/vignettes/qupflowR.Rmd) covers conditions, messages,
JSON, schema validation and a runnable synthetic external-method example. After
installing with vignettes, open `vignette("qupflowR", package = "qupflowR")`.
Use `help(package = "qupflowR")` for complete argument and return-value contracts,
and `citation("qupflowR")` for the installed package's citation.

Report reproducible problems with synthetic inputs at
<https://github.com/CTTIR/qupflowR/issues>. Contributor conventions are in the
[CTTIR contributing guide](https://github.com/CTTIR/.github/blob/main/CONTRIBUTING.md).
The local documentation site uses `themakR` and builds into `site/`; a local
build does not establish that the public website is deployed.

## Existing-method execution

`qp_run_external()` requires explicit trust, an executable/argument vector,
SHA-256 pins for declared executable/script/runtime/model/input files and a new
workspace. It uses a private child environment, checks inputs again after the
process, retains logs and a receipt, and hashes required outputs. Receipts may
contain private paths or caller environment values and belong with private run
artefacts, not in public repositories.

Install its optional dependencies with
`install.packages(c("digest", "processx", "fs"))`. The external-execution profile
is Linux-only. It is a hygiene boundary for
trusted code, not a sandbox. Callers must declare transitive dependencies and
validate analytical outputs themselves. `execution_complete` means process
success and declared output presence, not biological validity or equivalence.
Scripts, model versions, detector settings and measurement definitions are not
rewritten. An older QuPath command-line method can therefore be executed
independently of the planned QuPath 0.7/Java 25 live bridge.

## Validation and development

Run `testthat::test_local()` from R. Generated native-image tests require a
separate explicitly configured fixture tree; their skips do not qualify native
QuPath execution. The synthetic schema/geometry oracles are included. The Java bridge scaffold and synthetic fixture generator are included as
development sources under `tools/bridge`. Their unit tests are a separate
qualification and do not establish native integration or live QuPath execution.

The retained quality gate supports lint, API and coverage checks:

```sh
QUPFLOWR_CTTIR_GITHUB= Rscript tools/quality.R --mode all --report
```

An empty `QUPFLOWR_CTTIR_GITHUB` selects the hash-pinned vendored house linters;
no local sibling checkout is required. The committed API history and coverage
baseline are retained unchanged. Shared CI workflow callers are pinned to their
existing source revision. Hosted CI success, browser behaviour, native runtime
qualification and second-computer reproduction are separate evidence states.

## Licence

GPL (>= 3), with the full text in `LICENSE.md`. Package code is attributed to
the maintainer declared in DESCRIPTION. External engines and dependencies are
not bundled and retain their own licences. MIT consumers should use the agreed
external process/file interface rather than silently importing GPL code.

## Branding

Editable R sources and regeneration instructions are in
[tools/branding](https://github.com/CTTIR/qupflowR/tree/main/tools/branding).

## TODO after removing the local container setup

- [ ] Recreate the Linux test environment before the next package audit. The local Docker and Colima setup was removed on 4 November 2026 to free disk space.
- [ ] Review the saved Linux results before repeating completed work. The recorded R suite and coverage checks passed.
- [ ] Finish and verify the Java transport and R bridge client against a real QuPath installation.
- [ ] Run the native QuPath fixtures and GUI checks, then reproduce the workflow on a second computer.
- [ ] Run the full quality checks and hosted CI for the final revision before publication.
