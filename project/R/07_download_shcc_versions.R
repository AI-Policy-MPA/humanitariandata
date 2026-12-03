# 07_download_shcc_versions.R
#
# Downloads the earlier published versions of Insecurity Insight's attacks on
# health care data for one country from the Humanitarian Data Exchange (HDX),
# so the pilot year's record can be compared across releases
# (R/08_shcc_versions.R). The releases and their HDX resource ids are listed in
# R/countries.R. The current file is downloaded by R/03_download_shcc.R.
#
# All files are public on HDX under CC BY-SA; no key is needed.
#
# Writes (not pushed to GitHub):
#   data/raw/hdx_versions/<iso3>/<file>.xlsx
#   data/raw/hdx_versions/<iso3>/retrieved.csv   resource id, HDX dates, retrieval time, size, md5
#
# Run from the project/ folder:
#   Rscript R/07_download_shcc_versions.R        Ukraine (the default)
#   Rscript R/07_download_shcc_versions.R syr    any country in R/countries.R

library(readr)
source("R/hdx_helpers.R")   # hdx_resource(), hdx_download(): retry and check HDX downloads
source("R/countries.R")     # pick_country(), versions_dir()

cty <- pick_country()
dest_dir <- versions_dir(cty)
dir.create(dest_dir, recursive = TRUE, showWarnings = FALSE)
versions <- cty$releases

get_one <- function(i) {
  v <- versions[i, ]
  res <- list(result = hdx_resource(v$resource_id))
  path <- file.path(dest_dir, v$file)
  hdx_download(res$result$url, path)
  message("Saved ", path, "  (", res$result$name, ")")
  Sys.sleep(3)   # space out requests to HDX
  tibble(key = v$key, version = v$version, file = v$file, resource_id = v$resource_id,
         hdx_name = res$result$name, hdx_created = substr(res$result$created, 1, 10),
         hdx_last_modified = substr(res$result$last_modified, 1, 10),
         retrieved = format(Sys.time(), "%Y-%m-%d %H:%M:%S %Z"),
         bytes = file.size(path), md5 = unname(tools::md5sum(path)))
}

log <- bind_rows(lapply(seq_len(nrow(versions)), get_one))
write_csv(log, file.path(dest_dir, "retrieved.csv"))
print(select(log, key, version, hdx_last_modified, bytes))
