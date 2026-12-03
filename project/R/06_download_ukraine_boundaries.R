# 06_download_ukraine_boundaries.R
#
# Downloads simplified oblast (ADM1) boundaries for Ukraine, for the map in the
# pilot summary page.
#
# Source: geoBoundaries (William & Mary geoLab), gbOpen UKR ADM1, simplified
#   geometry, release commit 9469f09: 27 units, built from OpenStreetMap
#   (boundary year 2017). Licence: Open Data Commons Open Database License 1.0;
#   credit OpenStreetMap contributors and geoBoundaries.
#   API record: https://www.geoboundaries.org/api/current/gbOpen/UKR/ADM1/
#
# Writes (not pushed to GitHub):
#   data/raw/boundaries/geoBoundaries-UKR-ADM1_simplified.geojson
#   data/raw/boundaries/geoBoundaries-UKR-ADM1_simplified_retrieved.txt
#
# Run from the project/ folder:
#   Rscript R/06_download_ukraine_boundaries.R

library(httr2)

url <- paste0("https://github.com/wmgeolab/geoBoundaries/raw/9469f09/releaseData/",
              "gbOpen/UKR/ADM1/geoBoundaries-UKR-ADM1_simplified.geojson")
dest_dir <- "data/raw/boundaries"
dest <- file.path(dest_dir, "geoBoundaries-UKR-ADM1_simplified.geojson")
dir.create(dest_dir, recursive = TRUE, showWarnings = FALSE)

retrieved_at <- Sys.time()
invisible(request(url) |>
  req_user_agent("MPA 2479 class project (Brown University)") |>
  req_retry(max_tries = 3) |>
  req_perform(path = dest))

writeLines(c(
  "dataset: geoBoundaries gbOpen UKR ADM1, simplified (OpenStreetMap; ODbL 1.0)",
  paste("url:", url),
  paste("retrieved:", format(retrieved_at, "%Y-%m-%d %H:%M:%S %Z")),
  paste("bytes:", file.size(dest))
), sub("\\.geojson$", "_retrieved.txt", dest))

message("Saved ", dest, " (", file.size(dest), " bytes)")
