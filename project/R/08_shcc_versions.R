# 08_shcc_versions.R
#
# How the published SHCC record of attacks on health care in one country and
# year grew after the year ended: the number of incidents dated that year in
# each release on HDX, which incidents (by SiND Event ID) carry over from one
# release to the next, and when the incidents in the current file were entered.
# The releases for each country are listed in R/countries.R.
#
# Inputs (downloaded by R/07_download_shcc_versions.R and R/03_download_shcc.R):
#   data/raw/hdx_versions/<iso3>/*.xlsx, data/raw/hdx_versions/<iso3>/retrieved.csv
#   data/raw/hdx_<iso3>/2016-2026-<iso3>-attacks-on-health-care-incident-data.xlsx (+ _retrieved.txt)
#
# Each release is also counted from the pilot's start date (Ukraine: 24 February
# 2022, the date the first Ukraine release starts; other pilots: 1 January).
#
# Writes, in output/<iso3>_<year>/:
#   shcc_versions.csv        one row per release, with the size and md5 of its file
#   shcc_entry_timing.csv    share of the current record for the year entered by each date
#   shcc_first_release.csv   current incidents by the release they first appear in
# and data/processed/shcc_<iso3>_<year>_incidents.csv, one row per current
# incident (not pushed: derived from the SHCC file, which is not copied here).
#
# Run from the project/ folder:
#   Rscript R/08_shcc_versions.R        Ukraine (the default)
#   Rscript R/08_shcc_versions.R syr    any country in R/countries.R

library(readr)
library(readxl)
library(stringr)
source("R/countries.R")   # pick_country(), current_file(), versions_dir(), pilot_dir()

cty <- pick_country()
yr <- as.character(cty$year)
vdir <- versions_dir(cty)
cur_path <- current_file(cty)
out_dir <- pilot_dir(cty)

# Dates come as ISO text or as Excel day numbers; some files have an HXL tag row ("#date")
to_date <- function(x) {
  x <- as.character(x)
  out <- suppressWarnings(as.Date(substr(x, 1, 10), optional = TRUE))
  num <- suppressWarnings(as.numeric(x))
  use_num <- is.na(out) & !is.na(num)
  out[use_num] <- as.Date(floor(num[use_num]), origin = "1899-12-30")
  out
}
read_version <- function(file, date_col, id_col, country_filter = NA) {
  x <- suppressMessages(read_excel(file, sheet = 1, col_types = "text", .name_repair = "unique_quiet"))
  x <- x[!grepl("^#", x[[date_col]]), ]
  if (!is.na(country_filter)) x <- x[x$`Country ISO` == country_filter, ]
  tibble(id = x[[id_col]], date = to_date(x[[date_col]])) |>
    filter(format(date, "%Y") == yr)
}

# ---- Releases ---------------------------------------------------------------

rel <- cty$releases
log <- read_csv(file.path(vdir, "retrieved.csv"), show_col_types = FALSE, col_types = cols(.default = col_character()))
cur_log <- readLines(sub("[.]xlsx$", "_retrieved.txt", cur_path))
cur_posted <- str_match(paste(cur_log, collapse = "\n"), "hdx_last_modified: (\\d{4}-\\d{2}-\\d{2})")[, 2]

releases <- lapply(seq_len(nrow(rel)), \(i) read_version(file.path(vdir, rel$file[i]), rel$date_col[i],
                                                        rel$id_col[i], rel$country_filter[i]))
names(releases) <- rel$key
releases$current <- read_version(cur_path, "Date", "SiND Event ID")
labels <- c(setNames(rel$label, rel$key), current = cty$current_label)

if (!is.null(cty$same_incidents)) {
  stopifnot(setequal(releases[[cty$same_incidents[1]]]$id, releases[[cty$same_incidents[2]]]$id))
}

paths <- c(setNames(file.path(vdir, rel$file), rel$key), current = cur_path)

cur_ids <- releases$current$id
versions <- tibble(key = names(releases)) |>
  left_join(select(log, key, version, posted = hdx_last_modified), by = "key") |>
  mutate(
    version = coalesce(version, "current"),
    posted = coalesce(posted, cur_posted),
    label = unname(labels[key]),
    incidents = vapply(releases, nrow, 0L),
    from_start = vapply(releases, \(r) sum(r$date >= cty$start), 0L),
    ids_in_current = vapply(releases, \(r) sum(r$id %in% cur_ids), 0L),
    ids_not_in_current = incidents - ids_in_current,
    bytes = unname(file.size(paths[key])),
    md5 = unname(tools::md5sum(paths[key]))
  ) |>
  relocate(label, .after = key)

# ---- Current file: entry dates ----------------------------------------------

cur <- suppressMessages(read_excel(cur_path, sheet = 1, col_types = "text")) |>
  mutate(date = to_date(Date), entered = to_date(`Date Event Entered`)) |>
  filter(format(date, "%Y") == yr) |>
  transmute(sind_id = `SiND Event ID`, date, entered, lag_days = as.numeric(entered - date),
            admin1 = `Admin 1`)
stopifnot(nrow(cur) == nrow(releases$current))

# The release each current incident first appears in (by SiND Event ID)
order_keys <- cty$first_release_order
first_in <- vapply(cur$sind_id, function(i) {
  for (k in order_keys) if (i %in% releases[[k]]$id) return(k)
  NA_character_
}, "")
cur$first_release <- unname(first_in)

timing <- cty$checkpoints |>
  rowwise() |>
  mutate(entered_by = sum(cur$entered <= on, na.rm = TRUE)) |>
  ungroup() |>
  mutate(share_of_current = entered_by / nrow(cur))

first_release <- cur |>
  count(first_release) |>
  mutate(first_release = factor(first_release, order_keys)) |>
  arrange(first_release) |>
  mutate(label = unname(labels[as.character(first_release)]))

# ---- Save -------------------------------------------------------------------

dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
write_csv(versions, file.path(out_dir, "shcc_versions.csv"))
write_csv(timing, file.path(out_dir, "shcc_entry_timing.csv"))
write_csv(first_release, file.path(out_dir, "shcc_first_release.csv"))
write_csv(cur, sprintf("data/processed/shcc_%s_%s_incidents.csv", cty$iso3, yr))

print(select(versions, key, version, posted, incidents, from_start, ids_in_current, ids_not_in_current))
print(timing)
print(first_release)
message(sprintf("Current file: %d incidents in %s; median %s days from incident to entry.",
                nrow(cur), yr, median(cur$lag_days, na.rm = TRUE)))
