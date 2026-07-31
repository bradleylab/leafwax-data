#!/usr/bin/env Rscript
# build_deposit.R
#
# Rebuild the leafwax-data posterior deposit (14 <model>_posterior.rds files +
# manifest.json) from a fitted model run. Each deposit file is a 1,000-draw
# draws_df carrying the parameters the leafwax R package reads for prediction
# and inversion (global fixed effects, integration/scale parameters, and, for
# spatial models, the 125 knot-level z_intercept_spatial / z_slope_spatial
# coefficients). Per-observation arrays (alpha_spatial[i], mu[i], d2H_rep[i],
# log_lik[i], ...) are intentionally excluded to keep the deposit small.
#
# The v2.0.0 deposit (frozen great-circle run c2_run_20260626) was built by an
# ad-hoc, uncommitted script. This is the committed replacement: it inherits the
# v2.0.0 per-model column set (so the leafwax package loads the new files
# unchanged) and sources VALUES from a new run, with two deliberate chordal
# extensions the package expects (see load_posteriors.R / model_compatibility.R):
#   1. Each spatial (_sp) posterior is stamped attr(x, "spatial_metric") =
#      "chordal" (non-spatial models have no GP and are left unstamped). A
#      spatial posterior with no stamp is assumed "standardized" (legacy
#      great-circle), so an unstamped chordal deposit predicts with the wrong
#      metric.
#   2. RETAIN_ELEVATION_COEFS carries the beta_elev_bspline coefficients that the
#      legacy fit-save step dropped. The package's column-derived has_elevation
#      flips TRUE only for a deposit that carries them ("the chordal refit
#      retains them"); the released slope-based inversion does not consume them,
#      but the deposit is meant to be complete.
#
# Run from the leafwax-data repo root, against the chordal run:
#   LEAFWAX_RUN_DIR=../leafwax_working/results/c2_run_20260728_chordal/model_output \
#     Rscript build_deposit.R
#
# LEAFWAX_DATA_DIR overrides the output directory (default: current directory).
#
# Reproducibility: deterministic. Thinning is systematic (every k-th draw,
# k = ndraws / 1000); no RNG. saveRDS of identical draws yields identical bytes,
# so the manifest sha256 values are stable across rebuilds from the same run.

suppressPackageStartupMessages({
  library(posterior)
  library(jsonlite)
  library(digest)
})

TARGET_DRAWS <- 1000L
EXPECTED_MODELS <- 14L
DEPOSIT_VERSION <- "3.0.0"  # major bump: chordal metric changes every value vs
                            # v2.0.0. Confirm against the Zenodo release at publish.
N_OBS_CALIBRATION <- 1128L
MANUSCRIPT <- "Bradley (2026), Communications Earth and Environment"
# The spatial metric of this deposit. Justified by the RUN_MANIFEST_chordal.rds
# gate below (its presence is what makes the run chordal); the run's own attr is
# cross-checked against it when present.
CHORDAL_METRIC <- "chordal"
# Carry the elevation-spline coefficients the legacy fit-save step dropped. The
# nine elevation-fitting models gain beta_elev_bspline[1:13]; the other five are
# unchanged. See the header note (chordal extension 2).
RETAIN_ELEVATION_COEFS <- TRUE

run_dir  <- Sys.getenv("LEAFWAX_RUN_DIR", unset = "")
data_dir <- Sys.getenv("LEAFWAX_DATA_DIR", unset = ".")
if (!nzchar(run_dir)) {
  stop("Set LEAFWAX_RUN_DIR to the run's model_output dir, e.g. ",
       "../leafwax_working/results/c2_run_20260728_chordal/model_output")
}
# Guard against silently building from the frozen great-circle run: require the
# chordal run manifest at the run root (one level above model_output).
run_root <- dirname(normalizePath(run_dir, mustWork = TRUE))
if (!file.exists(file.path(run_root, "RUN_MANIFEST_chordal.rds"))) {
  stop("LEAFWAX_RUN_DIR is not a chordal run (no RUN_MANIFEST_chordal.rds at ",
       run_root, ").")
}
run_lineage <- basename(run_root)

# Models are exactly the set already present in the deposit; use each existing
# file's columns as the schema template so the rebuilt deposit is schema-identical.
deposit_files <- list.files(data_dir, pattern = "_posterior\\.rds$")
if (!length(deposit_files)) stop("no *_posterior.rds templates in ", data_dir)
models <- sub("_posterior\\.rds$", "", deposit_files)
if (length(models) != EXPECTED_MODELS) {
  stop("found ", length(models), " deposit templates in ", data_dir,
       ", expected ", EXPECTED_MODELS, " (incomplete deposit directory?)")
}
META_COLS <- c(".chain", ".iteration", ".draw")

# Read every template's parameter set BEFORE writing anything (the build
# overwrites these same files).
templates <- lapply(models, function(m) {
  cols <- colnames(readRDS(file.path(data_dir, paste0(m, "_posterior.rds"))))
  setdiff(cols, META_COLS)
})
names(templates) <- models

# Parameters to keep for a model: the v2.0.0 column set, plus (when retaining
# elevation) any beta_elev_bspline coefficients the run carries but the legacy
# template dropped.
keep_for <- function(model, run_vars) {
  keep <- templates[[model]]
  if (RETAIN_ELEVATION_COEFS) {
    keep <- union(keep, grep("^beta_elev_bspline\\[", run_vars, value = TRUE))
  }
  keep
}

# Did this model fit an elevation spline? config include_elevation is the
# fit-time source of truth (matches beta_elev presence in the run draws).
fitted_elevation <- function(model) {
  cfg_path <- file.path(run_dir, "_prepared_data", paste0("config_", model, ".rds"))
  if (!file.exists(cfg_path)) return(NA)  # unknown -> do not assert
  isTRUE(readRDS(cfg_path)$include_elevation)
}

# Subset a run's posterior to the deposit parameters, systematically thin to
# TARGET_DRAWS, and stamp the fitted spatial metric. Returns a draws_df.
build_one <- function(model) {
  pd <- readRDS(file.path(run_dir, model, "posterior_draws.rds"))
  keep_vars <- keep_for(model, variables(pd))
  missing <- setdiff(keep_vars, variables(pd))
  if (length(missing)) {
    stop(model, ": run is missing ", length(missing),
         " deposit parameters (e.g. ", paste(head(missing, 3), collapse = ", "), ")")
  }
  # A model that fitted an elevation spline must carry its coefficients when
  # RETAIN_ELEVATION_COEFS is on; otherwise it would silently ship has_elevation
  # = FALSE (e.g. an incomplete-postprocess run that dropped beta_elev).
  if (RETAIN_ELEVATION_COEFS && isTRUE(fitted_elevation(model)) &&
      !any(grepl("^beta_elev", keep_vars))) {
    stop(model, ": fitted an elevation spline but no beta_elev columns to deposit")
  }
  nd <- ndraws(pd)
  if (nd %% TARGET_DRAWS != 0L) {
    stop(model, ": ndraws ", nd, " not a multiple of ", TARGET_DRAWS,
         " (systematic thinning would not yield exactly ", TARGET_DRAWS, ")")
  }
  thinned <- thin_draws(subset_draws(pd, variable = keep_vars),
                        thin = nd %/% TARGET_DRAWS)
  if (ndraws(thinned) != TARGET_DRAWS) {
    stop(model, ": thinning yielded ", ndraws(thinned), " draws, expected ",
         TARGET_DRAWS)
  }
  df <- as_draws_df(thinned)  # subset/thin/as_draws_df drop attributes; re-stamp
  # Spatial (_sp) models are stamped CHORDAL_METRIC from the run-manifest gate
  # (not from the run's own attr, which the committed fit path may not write);
  # cross-check the run attr against it when present. Non-spatial models have no
  # GP, so no metric to record (kept as v2.0.0, package defaults are unused).
  if (grepl("_sp$", model)) {
    run_metric <- attr(pd, "spatial_metric")
    if (!is.null(run_metric) && !identical(run_metric, CHORDAL_METRIC)) {
      stop(model, ": run spatial_metric is '", run_metric, "', expected '",
           CHORDAL_METRIC, "'")
    }
    attr(df, "spatial_metric") <- CHORDAL_METRIC
  }
  df
}

file_entry <- function(path) {
  list(sha256 = digest(file = path, algo = "sha256"),
       size_bytes = as.integer(file.info(path)$size))
}

# Build every model in memory first, so a mid-run failure never leaves a mixed
# great-circle / chordal deposit on disk. Only then overwrite the files.
built <- lapply(models, build_one)
names(built) <- models

files_meta <- list()
for (m in models) {
  df <- built[[m]]
  out_path <- file.path(data_dir, paste0(m, "_posterior.rds"))
  saveRDS(df, out_path)
  files_meta[[paste0(m, "_posterior.rds")]] <- file_entry(out_path)
  metric <- attr(df, "spatial_metric")
  cat(sprintf("  %-28s %d draws x %d params  [%s]\n",
              m, nrow(df), ncol(df) - length(META_COLS),
              if (is.null(metric)) "non-spatial" else metric))
}

manifest <- list(
  version = DEPOSIT_VERSION,
  package = "leafwax",
  manuscript = MANUSCRIPT,
  n_models = length(models),
  draws_per_model = TARGET_DRAWS,
  n_obs_calibration = N_OBS_CALIBRATION,
  posterior_lineage = paste("chordal", run_lineage),
  generated = format(Sys.Date()),
  files = files_meta[order(names(files_meta))]
)
write_json(manifest, file.path(data_dir, "manifest.json"),
           auto_unbox = TRUE, pretty = TRUE)

cat(sprintf("\nWrote %d posteriors + manifest.json (v%s, lineage 'chordal %s') to %s\n",
            length(models), DEPOSIT_VERSION, run_lineage, normalizePath(data_dir)))
