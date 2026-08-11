# leafwax-data

Posterior draws backing the [`leafwax`](https://github.com/bradleylab/leafwax)
R package and Bradley (2026), "Geographic structure limits the generality of
leaf-wax isotope--precipitation relationships." This repository holds the full
chordal-distance posterior data (about 17 MiB across 14 models) that are excluded from the
package tarball.

## Contents

Fourteen `<model>_posterior.rds` files, one per hierarchical Bayesian
calibration model from Bradley (2026), *Communications Earth &
Environment*. Each file is a `posterior::draws_df` with 1000 stratified
draws across 8 chains, with columns named to match the 2026-07-28
chordal-distance calibration fit (n = 1,128 observations).

| Model | Spatial GP | Elevation | Vegetation | Interactions |
|---|---|---|---|---|
| `baseline` | – | – | – | – |
| `baseline_sp` | yes | – | – | – |
| `baseline_env` | – | yes | – | – |
| `baseline_env_sp` | yes | yes | – | – |
| `baseline_veg` | – | – | C4 + PFT | – |
| `baseline_veg_sp` | yes | – | C4 + PFT | – |
| `c4_only_sp` | yes | – | C4 only | – |
| `elevation_only_sp` | yes | yes | – | – |
| `elevation_c4_sp` | yes | yes | C4 only | – |
| `elevation_c4_interact_sp` | yes | yes | C4 only | yes |
| `full` | – | yes | C4 + PFT | – |
| `full_sp` | yes | yes | C4 + PFT | – |
| `full_interact` | – | yes | C4 + PFT | yes |
| `full_interact_sp` | yes | yes | C4 + PFT | yes |

Spatial models carry per-knot latent values
(`z_intercept_spatial[1..125]`, `z_slope_spatial[1..125]`) on a
125-point Fibonacci sphere lattice plus the GP hyperparameters
(`ls_intercept_km`, `ls_slope_km`, `sigma_intercept_spatial`,
`sigma_slope_spatial`).

`manifest.json` carries sha256 checksums, byte sizes, and the
manuscript reference; the leafwax package uses it to verify file
integrity after download.

Run `Rscript validate_deposit.R` from the repository root to verify every
checksum, file size, draw count, model name, and spatial-metric attribute.

## Use

The intended consumer is the leafwax R package. Complete posteriors can also be
loaded from a repository checkout or downloaded directly:

```r
url <- "https://raw.githubusercontent.com/bradleylab/leafwax-data/v3.0.0/baseline_sp_posterior.rds"
draws <- readRDS(url(url))
```

## Data version

The default branch contains posterior draws from the 2026-07-28 chordal-distance
calibration fit, produced with Stan 2.36 from 1,128 calibration observations.
`manifest.json` records the model schema, checksums, and file sizes. Archived
releases are immutable; cite the release corresponding to the files used in an
analysis.

## Citation

Citation metadata for the posterior data and associated manuscript are provided
in [`CITATION.cff`](CITATION.cff). Use the archived release identifier for the
version used in an analysis. The leafwax R package is cited separately.

## License

CC-BY 4.0. Reuse freely with attribution.
