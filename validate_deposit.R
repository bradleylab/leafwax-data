#!/usr/bin/env Rscript

suppressPackageStartupMessages({
  library(digest)
  library(jsonlite)
  library(posterior)
})

manifest_path <- Sys.getenv("LEAFWAX_MANIFEST", unset = "manifest.json")
data_dir <- dirname(manifest_path)
manifest <- jsonlite::read_json(manifest_path, simplifyVector = FALSE)

required <- c("version", "n_models", "draws_per_model", "files")
missing <- setdiff(required, names(manifest))
if (length(missing) > 0L) {
  stop("Manifest is missing: ", paste(missing, collapse = ", "))
}

expected_files <- sort(names(manifest$files))
actual_files <- sort(basename(list.files(
  data_dir,
  pattern = "_posterior\\.rds$",
  full.names = TRUE
)))
if (!identical(actual_files, expected_files)) {
  stop("Posterior file set does not match manifest.json")
}
if (length(expected_files) != as.integer(manifest$n_models)) {
  stop("Manifest n_models does not match its file list")
}

for (file in expected_files) {
  path <- file.path(data_dir, file)
  entry <- manifest$files[[file]]
  actual_size <- unname(file.info(path)$size)
  actual_sha <- digest::digest(file = path, algo = "sha256")
  if (!identical(actual_size, as.numeric(entry$size_bytes))) {
    stop(file, ": size mismatch")
  }
  if (!identical(actual_sha, entry$sha256)) {
    stop(file, ": sha256 mismatch")
  }

  draws <- readRDS(path)
  if (!posterior::is_draws(draws)) stop(file, ": object is not a posterior draws object")
  if (posterior::ndraws(draws) != as.integer(manifest$draws_per_model)) {
    stop(file, ": draw-count mismatch")
  }
  metric <- attr(draws, "spatial_metric")
  is_spatial <- grepl("_sp_posterior\\.rds$", file)
  if (is_spatial && !identical(metric, "chordal")) {
    stop(file, ": missing chordal spatial_metric attribute")
  }
  if (!is_spatial && !is.null(metric)) {
    stop(file, ": non-spatial posterior has a spatial_metric attribute")
  }
}

cat(
  "Validated", length(expected_files), "posterior files for data version",
  manifest$version, "\n"
)
