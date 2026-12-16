# 03_download_shcc.R
#
# Downloads Insecurity Insight's current attacks on health care incident file
# for one country from HDX, the comparison record for the pilot (Stage 4, Match).
# The country's HDX dataset and file are set in R/countries.R. For Ukraine:
#   "2016-2026 UKR Attacks on Health Care Incident Data.xlsx", in
#   https://data.humdata.org/dataset/ukraine-data-on-attacks-on-aid-operations-education-health-and-protection
#   License on HDX: CC BY-SA. Cite the dataset name, period covered and retrieval date.
#
# The file is updated in place, so the script asks HDX for the current download
# link and records the date retrieved next to the file.
#
# The repository keeps the files the results use (HDX keeps no earlier copy);
# running this script replaces them with HDX's newest file.
#
# Writes:
#   data/raw/hdx_<iso3>/2016-2026-<iso3>-attacks-on-health-care-incident-data.xlsx
#   data/raw/hdx_<iso3>/2016-2026-<iso3>-attacks-on-health-care-incident-data_retrieved.txt
#
# Run from the project/ folder:
#   Rscript R/03_download_shcc.R        Ukraine (the default)
#   Rscript R/03_download_shcc.R syr    any country in R/countries.R

source("R/hdx_helpers.R")   # hdx_resource(), hdx_download(): retry and check HDX downloads
source("R/countries.R")     # pick_country(), current_file()

cty <- pick_country()
dest <- current_file(cty)
dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)

# ---- Look up the current download link --------------------------------------

resource <- list(result = hdx_resource(cty$current_resource))
url <- resource$result$url
message("File: ", resource$result$name, " (last modified on HDX ", resource$result$last_modified, ")")

# ---- Download ---------------------------------------------------------------

retrieved_at <- Sys.time()
hdx_download(url, dest)

# Record where and when the file came from, next to the file
writeLines(c(
  paste0("dataset: Insecurity Insight, ", cty$name, " (", toupper(cty$iso3),
         ") attacks on health care incident data (HDX)"),
  paste("file:", resource$result$name),
  paste("hdx_last_modified:", resource$result$last_modified),
  paste("url:", url),
  paste("retrieved:", format(retrieved_at, "%Y-%m-%d %H:%M:%S %Z")),
  paste("bytes:", file.size(dest))
), sub("[.]xlsx$", "_retrieved.txt", dest))

message("Saved ", dest, " (", file.size(dest), " bytes)")
