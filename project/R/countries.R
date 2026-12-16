# countries.R
#
# Settings for each pilot, sourced by R/03_download_shcc.R,
# R/07_download_shcc_versions.R, R/08_shcc_versions.R and R/11_match_shcc.R
# (not run on its own). To add a country, add an entry with the same fields
# and, if its area names vary in spelling, an `admin1` function like those below.
#
# SHCC files: Insecurity Insight, attacks on health care incident data on the
# Humanitarian Data Exchange (HDX), CC BY-SA. `current` is the file updated in
# place (2016 to 2026); `releases` are the earlier files that cover the pilot
# year, oldest first, with the HDX resource id of each. `version` is the date
# the file states or the month HDX first published it.

suppressPackageStartupMessages(library(dplyr))
library(stringr)

release <- function(key, resource_id, version, file, label, date_col = "Date",
                    id_col = "SiND Event ID", country_filter = NA_character_) {
  tibble(key, resource_id, version, file, label, date_col, id_col, country_filter)
}

# First-level areas: the model writes names as the report spells them, SHCC as
# its own gazetteer does. Each country's `admin1` function turns both into one
# name per area. The common part drops the area word and "No Information".
admin1_basic <- function(x) {
  x <- str_squish(as.character(x))
  x <- str_remove(x, regex("\\s+(oblast|governorate|province|state|region)$", ignore_case = TRUE))
  if_else(is.na(x) | x %in% c("", "No Information"), NA_character_, x)
}
# Lower case, letters only, without the Arabic article, for comparing spellings
spelling_key <- function(x) {
  str_remove_all(str_remove(str_to_lower(x), "^(al|ar|as|ad|an|ash|az)[- ]"), "[^a-z]")
}

# Ukraine. Kyiv city and Kyiv Oblast are one area, because SHCC records most
# attacks in the city under Kyiv Oblast; SHCC's Kyiv city districts belong to it too.
admin1_ukr <- function(x) {
  x <- admin1_basic(x)
  case_when(
    is.na(x) ~ NA_character_,
    x == "Leninsky District" ~ NA_character_,              # district name used in several cities
    x %in% c("Kyiv", "Kyiv city") ~ "Kyiv",
    str_detect(x, regex("district$", ignore_case = TRUE)) ~ "Kyiv",
    x %in% c("Zaporizhia", "Zaporizhzhia") ~ "Zaporizhzhia",
    x == "Poltova" ~ "Poltava",
    x %in% c("Crimea", "Crimean Peninsula") ~ "Crimea",
    x %in% c("Beryslav Raion", "Kherson Raion") ~ "Kherson",
    TRUE ~ x
  )
}

# Syria: SHCC's governorate names, with the other common English spellings
admin1_syr <- function(x) {
  x <- admin1_basic(x)
  k <- spelling_key(x)
  case_when(
    is.na(x) ~ NA_character_,
    k %in% c("idlib", "idleb") ~ "Idleb",
    k %in% c("hasaka", "hasakah", "hasakeh", "hassakeh", "hasakah") ~ "Al-Hasaka",
    k %in% c("dara", "daraa", "deraa") ~ "Dar'a",
    k == "deirezzor" ~ "Deir ez-Zor",
    k %in% c("rifdimashq", "ruraldamascus", "damascusrural") ~ "Rif Dimashq",
    k %in% c("raqqa", "raqqah") ~ "Ar-Raqqa",
    k %in% c("suweida", "sweida", "suwayda", "suwaida") ~ "As-Suweida",
    k %in% c("latakia", "lattakia") ~ "Latakia",
    k %in% c("tartus", "tartous") ~ "Tartus",
    k == "quneitra" ~ "Al-Quneitra",
    k %in% c("aleppo", "hama", "homs", "damascus") ~ str_to_title(k),
    TRUE ~ x
  )
}

# oPt: SHCC uses Gaza Strip, West Bank and East Jerusalem, and once a Gaza governorate
admin1_pse <- function(x) {
  x <- admin1_basic(x)
  case_when(
    is.na(x) ~ NA_character_,
    str_detect(x, regex("gaza|khan yunis|khan younis|rafah|deir al-balah|north gaza", ignore_case = TRUE)) ~ "Gaza Strip",
    str_detect(x, regex("jerusalem", ignore_case = TRUE)) ~ "East Jerusalem",
    str_detect(x, regex("west bank|jenin|tubas|tulkarm|nablus|qalqiliya|qalqilya|salfit|ramallah|jericho|bethlehem|hebron",
                         ignore_case = TRUE)) ~ "West Bank",
    TRUE ~ x
  )
}

countries <- list(

  ukr = list(
    name = "Ukraine", aliases = character(0), year = 2022, start = as.Date("2022-02-24"),
    admin1_term = "oblast", admin1 = admin1_ukr,
    hdx_dataset = "ukraine-data-on-attacks-on-aid-operations-education-health-and-protection",
    current_resource = "03db9083-4f16-4337-b20b-26aae4fe59dc",
    current_label = "2016-2026 Ukraine attacks on health care incident data",
    releases = bind_rows(
      release("dd_2023", "fda60192-af59-4bc6-873b-b5311fb8caf9", "v. 21 February 2023",
              "ukr_2022_destruction_and_devastation.xlsx",
              "Destruction and Devastation (with PHR and partners)", "ISODate", "eventSindID"),
      release("shcc_2022_global", "7106abfe-384a-4e26-86ab-eed828e91d63", "v. May 2023",
              "shcc_2022_incident_data_global.xlsx", "SHCC 2022 incident data, all countries",
              country_filter = "UKR"),
      release("ukr_2022", "6f52a8c9-d210-4585-892b-2b7c31896014", "v. May 2023",
              "ukr_2022_shcc_health_care_data.xlsx", "SHCC 2022 Ukraine health care data"),
      release("ukr_2022_2024", "df070087-61ef-4095-82a5-5d28f7fc1214", "v. May 2025",
              "ukr_2022_2024_shcc_health_care_data.xlsx", "SHCC 2022-2024 Ukraine health care data"),
      release("ukr_2022_2025", "845ff66c-9371-492e-8b68-c8e9305a8087", "v. May 2026",
              "ukr_2022_2025_shcc_health_care_data.xlsx", "SHCC 2022-2025 Ukraine health care data",
              id_col = "Event ID")
    ),
    # The May 2023 Ukraine file and the May 2023 all-countries file hold the same
    # incidents, so only the all-countries file is used for "first release"
    same_incidents = c("ukr_2022", "shcc_2022_global"),
    first_release_order = c("dd_2023", "shcc_2022_global", "ukr_2022_2024", "ukr_2022_2025", "current"),
    checkpoints = tibble(
      label = c("31 Dec 2022", "First release, Feb 2023", "SHCC annual data, May 2023",
                "31 Dec 2023", "May 2025 release", "May 2026 release"),
      on = as.Date(c("2022-12-31", "2023-02-20", "2023-05-31", "2023-12-31", "2025-05-16", "2026-06-30"))
    )
  ),

  syr = list(
    name = "Syria", aliases = "Syrian Arab Republic", year = 2023, start = as.Date("2023-01-01"),
    admin1_term = "governorate", admin1 = admin1_syr,
    hdx_dataset = "syria-violent-and-threatening-incidents-against-healthcare",
    current_resource = "16febfd2-0c56-49fd-b98d-6d08ecffb7f7",
    current_label = "2016-2026 Syria attacks on health care incident data",
    releases = bind_rows(
      release("syr_2023", "8ede520f-84ac-45b6-aa66-621686778a19", "v. May 2024",
              "syr_2023_shcc_health_care_data.xlsx", "SHCC 2023 Syria health care data"),
      release("syr_2022_2024", "8ca81c34-be77-430f-9743-9d324caea3ce", "v. May 2025",
              "syr_2022_2024_shcc_health_care_data.xlsx", "SHCC 2022-2024 Syria health care data")
      # "2023-2025 SYR SHCC Health Care Data" (v. May 2026, HDX resource
      # d1ccb0be-0d9e-4de8-8b88-5c9fec30fbf0) holds only incidents dated 2025, so it
      # is not a release of the 2023 record and is left out
    ),
    same_incidents = NULL,
    first_release_order = c("syr_2023", "syr_2022_2024", "current"),
    checkpoints = tibble(
      label = c("31 Dec 2023", "First release, May 2024", "31 Dec 2024", "May 2025 release", "June 2026 release"),
      on = as.Date(c("2023-12-31", "2024-05-21", "2024-12-31", "2025-05-16", "2026-06-30"))
    )
  ),

  pse = list(
    name = "occupied Palestinian territory",
    aliases = c("Occupied Palestinian Territory", "Palestine", "State of Palestine", "Gaza", "West Bank"),
    year = 2023, start = as.Date("2023-01-01"), admin1_term = "area", admin1 = admin1_pse,
    hdx_dataset = "opt-violent-and-threatening-incidents-against-healthcare",
    current_resource = "e5e62e1c-7350-416a-8077-10c948652d84",
    current_label = "2016-2026 oPt attacks on health care incident data",
    releases = bind_rows(
      release("pse_2023", "13f16126-10a4-4860-bee6-947a9cb09719", "v. May 2024",
              "pse_2023_shcc_health_care_data.xlsx", "SHCC 2023 oPt health care data"),
      release("pse_2023_2024", "dbe8462e-ea26-43ab-8d04-0b67e90c7654", "v. May 2025",
              "pse_2023_2024_shcc_health_care_data.xlsx", "SHCC 2023-2024 oPt health care data"),
      release("pse_2023_2025", "35ab13d8-c6d3-4adb-9796-c559d3e46af3", "v. June 2026",
              "pse_2023_2025_shcc_health_care_data.xlsx",
              "SHCC 2023-2025 oPt health care data (holds part of 2023 only)",
              id_col = "Event ID")
    ),
    same_incidents = NULL,
    first_release_order = c("pse_2023", "pse_2023_2024", "pse_2023_2025", "current"),
    checkpoints = tibble(
      label = c("31 Dec 2023", "First release, May 2024", "31 Dec 2024", "May 2025 release", "June 2026 release"),
      on = as.Date(c("2023-12-31", "2024-05-21", "2024-12-31", "2025-05-16", "2026-06-30"))
    )
  )
)

# Later years. The model runs on 2025 use the same settings as the first pilots,
# except the period, the releases that hold incidents dated that year, and the
# checkpoints. Ukraine's May 2026 file is the only earlier release that holds 2025;
# no earlier Syria release was downloaded, so Syria 2025 uses the current file only.
later_years <- list(
  ukr = list(`2025` = list(
    start = as.Date("2025-01-01"), releases = "ukr_2022_2025", same_incidents = NULL,
    first_release_order = c("ukr_2022_2025", "current"),
    checkpoints = tibble(label = c("31 Dec 2025", "May 2026 release"),
                         on = as.Date(c("2025-12-31", "2026-06-30")))
  )),
  syr = list(`2025` = list(
    start = as.Date("2025-01-01"), releases = character(0), same_incidents = NULL,
    first_release_order = "current",
    checkpoints = tibble(label = c("31 Dec 2025", "30 Jun 2026"),
                         on = as.Date(c("2025-12-31", "2026-06-30")))
  ))
)

# The country chosen on the command line (first three-letter argument), default
# Ukraine, and the year (a four-digit argument), default the country's first pilot year
pick_country <- function(args = commandArgs(trailingOnly = TRUE)) {
  iso3 <- c(grep("^[a-z]{3}$", tolower(args), value = TRUE), "ukr")[1]
  if (!iso3 %in% names(countries)) stop("No settings for '", iso3, "' in R/countries.R.")
  cty <- c(list(iso3 = iso3), countries[[iso3]])
  yr <- grep("^20[0-9]{2}$", args, value = TRUE)[1]
  if (!is.na(yr) && as.integer(yr) != cty$year) {
    s <- later_years[[iso3]][[yr]]
    if (is.null(s)) stop("No settings for ", cty$name, " ", yr, " in R/countries.R.")
    cty$year <- as.integer(yr)
    cty$start <- s$start
    cty$releases <- filter(cty$releases, key %in% s$releases)
    cty["same_incidents"] <- list(s$same_incidents)
    cty$first_release_order <- s$first_release_order
    cty$checkpoints <- s$checkpoints
  }
  cty
}

# Where each pilot's files go
current_file <- function(cty) {
  sprintf("data/raw/hdx_%s/2016-2026-%s-attacks-on-health-care-incident-data.xlsx", cty$iso3, cty$iso3)
}
versions_dir <- function(cty) file.path("data/raw/hdx_versions", cty$iso3)
pilot_dir <- function(cty) file.path("output", sprintf("%s_%d", cty$iso3, cty$year))
