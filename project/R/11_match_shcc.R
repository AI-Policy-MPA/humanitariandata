# 11_match_shcc.R
#
# Compares the attacks on health care that the model found in ReliefWeb reports
# (R/09_code_reports_llm.R, stages 2 and 3 of the Analysis Plan) with Insecurity
# Insight's SHCC record of attacks on health care for the same country and year
# (the current file on HDX, R/03_download_shcc.R, and its release history,
# R/08_shcc_versions.R). Works for any pilot set up in R/countries.R.
#
# Steps
#   1. Incidents. From the reports the model coded `attack_hc = yes`, keep the
#      incidents in the pilot country, in the pilot period, not dated after the
#      report's own date, with a first-level area (oblast, governorate), and not
#      carried out by a non-conflict actor. Day level: incidents dated to the day.
#      Month level: incidents dated to the day or to the month.
#   2. Events. The same attack is reported many times. Incidents with the same
#      date (or month), area and settlement are one event, or as many events as
#      the one report that lists most of them describes. An incident with no
#      settlement is dropped as a repeat when an event with a settlement has the
#      same date and area; otherwise it is an event of its own. Each event records
#      whether any report of it came from an organisation other than Insecurity
#      Insight, which posts its own updates on ReliefWeb.
#   3. Matching. A day-level event matches an SHCC incident in the same area whose
#      date is within `window` days; a month-level event, one in the same area and
#      month. Each SHCC incident is used once; the closest dates are paired first.
#      The public SHCC file gives no place below the area (coordinates are
#      withheld) and no description, so date and area are all that can be
#      compared. A day-level event left over that has a matched event in the same
#      settlement one day before or after is marked as a likely repeat (an attack
#      at night is dated either day). The rest are then paired, the same way, with
#      SHCC incidents that give no area ("possibly in SHCC").
#   4. Coincidence. Where attacks are frequent an SHCC incident falls near almost any
#      date. Step 3 is repeated with every event moved 7, 14, 21 and 28 days (day
#      level) or 1, 2 and 3 months (month level) earlier and later; the average
#      share matched then is the probability of matching by coincidence.
#   5. Fields. For day-level events matched to an SHCC incident, each detail the
#      model coded (codebook v2) is set beside the SHCC column for the same thing:
#      who did it, the weapon, damage, ambulances, health workers killed, injured,
#      kidnapped or arrested, and so on. Agreement is compared with the agreement
#      between the events and the SHCC incidents they meet when their dates are
#      moved (step 4), which shows how much agreement the base rates alone produce.
#   6. Profile and response details. The share of month-level events with each
#      feature, beside the share of SHCC incidents in the same period; and the
#      details SHCC does not publish (deaths of patients and others, intent as
#      reported, signs of intent, effect on care), overall and for each force.
#   7. Timeliness. Days from the attack to the first ReliefWeb report of it, and,
#      for matched events, from that report to the day SHCC entered the incident
#      and to the day the incident was first published on HDX.
#   8. Checks (Ukraine). The model's codes for the 20 hand-coded reports,
#      and the model's WHO totals against those found by the text pattern (R/10).
#
# Reads
#   data/processed/llm_runs/extract_<iso3>_<year>_<run>_reports.csv, _incidents.csv,
#     _totals.csv                                    (latest run of R/09 for the pilot)
#   data/processed/reliefweb_<iso3>_2022_2026_reports.csv   report dates and links (R/05)
#   data/raw/hdx_<iso3>/2016-2026-<iso3>-attacks-on-health-care-incident-data.xlsx (R/03)
#   data/processed/shcc_<iso3>_<year>_incidents.csv   first release of each incident (R/08)
#   output/<iso3>_<year>/shcc_versions.csv             release dates (R/08)
#   Ukraine only: data/processed/reliefweb_quoted_totals.csv (R/10),
#     ../hand-coding/data/processed/hand_codes_20.xlsx and llm_runs/sample20_*.csv
#
# Writes, to output/<iso3>_<year>/
#   llm_funnel.csv       reports, incidents and events kept at each step
#   llm_match.csv        match rates by level and window, with the probability of
#                        matching by coincidence (columns chance_*)
#   llm_by_month.csv     events and SHCC incidents by month
#   llm_by_area.csv      events, matches and matches by coincidence, by area
#   llm_by_source.csv    day-level events reported only by Insecurity Insight or not
#   llm_timeliness.csv   days to first report, SHCC entry and publication
#   llm_fields.csv       model and SHCC coding of the same matched attacks, field by field
#   llm_profile.csv      share of the model's events and of SHCC incidents with each feature
#   llm_response.csv     details for response that SHCC does not publish
#   llm_forces.csv       the same details for each force named in the reports
#   Ukraine only: llm_hand_code_check.csv, llm_totals_check.csv
# and data/processed/llm_events_<iso3>_<year>.csv, one row per event (day level, then
# month-only events), with what the model coded and its SHCC match.
# Writes, locally only (output/local/ is not pushed: it holds SHCC event descriptions),
# when a release with descriptions exists (Ukraine, February 2023):
#   output/local/match_check_<iso3>_<year>.csv
#
# Run from the project/ folder, after R/08 and R/09 --collect:
#   Rscript R/11_match_shcc.R ukr run=20261202_222807
#   Rscript R/11_match_shcc.R syr run=20261202_222853
# run= names the model run of R/09 by its ID (or by its path without
# _incidents.csv); these two are the runs the results use. Without run=, the
# latest run for the pilot in data/processed/llm_runs/ is used.

suppressPackageStartupMessages(library(dplyr))
library(readr)
library(readxl)
library(stringr)
library(tidyr)
source("R/countries.R")

args <- commandArgs(trailingOnly = TRUE)
cty <- pick_country(args)
year <- cty$year
start <- cty$start
end <- as.Date(sprintf("%d-12-31", year))
main_window <- 1                       # days either side, for the headline figures
windows <- c(0, 1, 3, 7)
shifts <- c(-28, -21, -14, -7, 7, 14, 21, 28)
month_shifts <- c(-3, -2, -1, 1, 2, 3)
out_dir <- pilot_dir(cty)
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
area_word <- str_to_sentence(cty$admin1_term)

# ---- Inputs -------------------------------------------------------------------

run_arg <- sub("^run=", "", grep("^run=", args, value = TRUE))
if (length(run_arg) == 1 && str_detect(run_arg, "^\\d{8}_\\d{6}$")) {
  # A run ID alone, e.g. run=20261202_222807: the run of R/09 for this pilot
  stem <- sprintf("data/processed/llm_runs/extract_%s_%d_%s", cty$iso3, year, run_arg)
  if (!file.exists(paste0(stem, "_incidents.csv"))) {
    stop("No model run ", run_arg, " for ", cty$name, " ", year, " in data/processed/llm_runs/.")
  }
} else if (length(run_arg) == 1) {
  stem <- run_arg
} else {
  inc_files <- list.files("data/processed/llm_runs",
                          pattern = sprintf("^extract_%s_%d_\\d{8}_\\d{6}_incidents\\.csv$", cty$iso3, year),
                          full.names = TRUE)
  if (length(inc_files) == 0) {
    stop("No model results for ", cty$name, " ", year, ". Run R/09_code_reports_llm.R ",
         cty$iso3, " ", year, " --collect first.")
  }
  stem <- sub("_incidents\\.csv$", "", max(inc_files))
}
run_id <- str_extract(stem, "\\d{8}_\\d{6}")

reports <- read_csv(paste0(stem, "_reports.csv"), show_col_types = FALSE, col_types = cols(rw_id = "c"))
incidents <- read_csv(paste0(stem, "_incidents.csv"), show_col_types = FALSE,
                      col_types = cols(rw_id = "c", incident_date = "c", incident_month = "c",
                                       .default = col_guess()))
totals <- read_csv(paste0(stem, "_totals.csv"), show_col_types = FALSE, col_types = cols(rw_id = "c"))

rw <- read_csv(sprintf("data/processed/reliefweb_%s_2022_2026_reports.csv", cty$iso3), show_col_types = FALSE,
               col_types = cols(rw_id = "c")) |>
  select(rw_id, report_date = date_original, source, title, url)

shcc_file <- current_file(cty)
if (!file.exists(shcc_file)) stop("SHCC file missing. Run R/03_download_shcc.R ", cty$iso3, " first.")

# Dates come as ISO text or as Excel day numbers (as in R/08)
to_date <- function(x) {
  x <- as.character(x)
  out <- suppressWarnings(as.Date(substr(x, 1, 10), optional = TRUE))
  num <- suppressWarnings(as.numeric(x))
  use_num <- is.na(out) & !is.na(num)
  out[use_num] <- as.Date(floor(num[use_num]), origin = "1899-12-30")
  out
}
month_index <- function(d) as.numeric(format(d, "%Y")) * 12 + as.numeric(format(d, "%m")) - 1
month_label <- function(i) sprintf("%d-%02d", i %/% 12, i %% 12 + 1)
num <- function(x) coalesce(suppressWarnings(as.numeric(x)), 0)

first_release <- read_csv(sprintf("data/processed/shcc_%s_%d_incidents.csv", cty$iso3, year),
                          show_col_types = FALSE, col_types = cols(sind_id = "c")) |>
  select(sind_id, first_release)
release_dates <- read_csv(file.path(out_dir, "shcc_versions.csv"), show_col_types = FALSE) |>
  select(first_release = key, published = posted)

# The SHCC columns that the codebook's fields follow (docs/codebook_extract_v2.md),
# reduced to the groups both sources can express
state_perp <- c("Government: Military", "Foreign Forces: Military", "Police",
                "Government/Self-Declared Government")
explosive_weapon <- "Aerial Bomb|Missile|Shelling|Artillery|Rocket|Mortar|Cluster|Explosive|Mine|IED|Grenade|Drone"

# SHCC incidents from four months before the pilot year to four months after it,
# so that moved dates (step 4) still have SHCC incidents to meet
shcc <- suppressMessages(read_excel(shcc_file, sheet = 1, col_types = "text")) |>
  filter(!str_detect(Date, "^#")) |>
  transmute(
    sind_id = `SiND Event ID`, date = to_date(Date), entered = to_date(`Date Event Entered`),
    area = cty$admin1(`Admin 1`),
    s_perp = case_when(`Reported Perpetrator` %in% state_perp ~ "state",
                       `Reported Perpetrator` == "NSA" ~ "non_state",
                       `Reported Perpetrator` == "Multiple" ~ "multiple",
                       `Reported Perpetrator` == "No Information" | is.na(`Reported Perpetrator`) ~ "unknown",
                       TRUE ~ "other"),
    s_weapon = case_when(str_detect(`Weapon Carried/Used`, explosive_weapon) ~ "explosive",
                         str_detect(`Weapon Carried/Used`, "Firearm|Sniper") ~ "firearms",
                         str_detect(`Weapon Carried/Used`, "No Information") | is.na(`Weapon Carried/Used`) ~ "unknown",
                         TRUE ~ "other_or_none"),
    s_destroyed = num(`Number of Attacks on Health Facilities Reporting Destruction`) > 0,
    s_damaged = s_destroyed | num(`Number of Attacks on Health Facilities Reporting Damaged`) > 0,
    s_in_facility = `Location of Incident` %in% "Health Building",
    s_near = num(`Vicinity of Health Facility Affected`) > 0,
    s_entry = num(`Forceful Entry into Health Facility`) > 0,
    s_occupation = num(`Occupation of Health Facility`) > 0,
    s_transport = num(`Health Transportation Destroyed`) + num(`Health Transportation Damaged`) +
      num(`Health Transportation Stolen/Hijacked`) > 0,
    s_supplies = `Affects Access to Medicines, Vaccines And Other Health Products` %in% "True",
    s_hw_killed = num(`Health Workers Killed`) > 0,
    s_hw_injured = num(`Health Workers Injured`) > 0,
    s_hw_kidnapped = num(`Health Workers Kidnapped`) > 0,
    s_hw_arrested = num(`Health Workers Arrested`) > 0,
    s_ems = !`Attacks on Emergency Medical Services` %in% c("NotApplicable", NA),
    s_children = !`Children's Health Services Affected` %in% c("NotApplicable", NA) |
      !`Attacks On Children's Hospitals` %in% c("NotApplicable", NA) |
      !`Women's Health Services Affected` %in% c("NotApplicable", NA),
    s_utilities = !`Hospital Utilities Affected` %in% c("NotApplicable", NA)
  ) |>
  filter(date >= as.Date(sprintf("%d-09-01", year - 1)), date <= as.Date(sprintf("%d-04-30", year + 1))) |>
  left_join(first_release, by = "sind_id") |>
  mutate(first_release = if_else(format(date, "%Y") == as.character(year) & is.na(first_release),
                                 "current", first_release)) |>
  left_join(release_dates, by = "first_release") |>
  mutate(s_idx = row_number(), in_period = date >= start & date <= end, mon = month_index(date))

# ---- 1. Incidents -----------------------------------------------------------------

coded <- reports |> filter(result == "succeeded", !is.na(attack_hc))
yes_ids <- coded$rw_id[coded$attack_hc == "yes"]

explosive_model <- c("air_strike", "drone", "missile", "rocket", "shelling_or_artillery", "cluster_munition",
                     "mine_or_ied", "unspecified_explosive")
inc <- incidents |>
  filter(rw_id %in% yes_ids) |>
  left_join(rw, by = "rw_id") |>
  mutate(
    date = as.Date(incident_date, optional = TRUE),
    day_dated = !is.na(date) & date_basis %in% c("stated", "worked_out"),
    mon = case_when(day_dated ~ month_index(date),
                    str_detect(coalesce(incident_month, ""), "^\\d{4}-\\d{2}$") ~
                      month_index(as.Date(paste0(incident_month, "-01"), optional = TRUE))),
    area = cty$admin1(admin1),
    in_country = str_to_lower(country) %in% str_to_lower(c(cty$name, cty$aliases)),
    # The same groups as the SHCC columns above
    m_perp = case_when(perpetrator_type %in% c("state_military", "state_police_or_security", "state_authorities") ~ "state",
                       perpetrator_type == "non_state_armed_group" ~ "non_state",
                       perpetrator_type == "multiple" ~ "multiple",
                       perpetrator_type %in% c("unidentified_armed_men", "not_stated") ~ "unknown",
                       TRUE ~ "other"),
    m_weapon = case_when(weapon %in% explosive_model ~ "explosive",
                         weapon == "firearms" ~ "firearms",
                         weapon %in% c("no_direct_violence", "arson_or_other") ~ "other_or_none",
                         TRUE ~ "unknown"),
    m_destroyed = facility_harm %in% "destroyed",
    m_damaged = facility_harm %in% c("destroyed", "damaged"),
    m_in_facility = location %in% "in_facility",
    m_near = location %in% "near_facility",
    m_entry = armed_entry %in% "yes",
    m_occupation = military_occupation %in% "yes",
    m_transport = transport_harm %in% c("destroyed", "damaged", "stolen_or_hijacked"),
    m_supplies = supplies_looted %in% "yes",
    m_hw_killed = coalesce(hw_killed, 0) > 0,
    m_hw_injured = coalesce(hw_injured, 0) > 0,
    m_hw_kidnapped = coalesce(hw_kidnapped, 0) > 0,
    m_hw_arrested = coalesce(hw_arrested, 0) > 0,
    m_ems = emergency_services %in% "yes",
    m_children = children_or_maternity %in% "yes",
    m_utilities = utilities_hit %in% "yes"
  )

# Day level: the filters of the first Ukraine run, with the country check before them
steps <- list(
  "Incidents the model listed" = rep(TRUE, nrow(inc)),
  "In the pilot country" = inc$in_country,
  "Dated to the day" = inc$day_dated,
  "In the pilot period" = inc$date >= start & inc$date <= end,
  "Not after the report's own date" = inc$date <= inc$report_date,
  "Area given" = !is.na(inc$area),
  "Not a non-conflict actor" = inc$perpetrator_type != "non_conflict_actor"
)
names(steps)[4] <- sprintf("Between %d %s and %d %s", as.integer(format(start, "%d")), format(start, "%b"),
                            as.integer(format(end, "%d")), format(end, "%b %Y"))
names(steps)[6] <- paste(area_word, "given")
keep <- rep(TRUE, nrow(inc))
funnel_inc <- list()
for (s in names(steps)) {
  keep <- keep & coalesce(steps[[s]], FALSE)
  funnel_inc[[s]] <- sum(keep)
}
kept_day <- inc[keep, ]

# Month level: dated to the day or the month
msteps <- list(
  "In the pilot country" = inc$in_country,
  "Dated to the day or the month, in the pilot period" =
    !is.na(inc$mon) & inc$mon >= month_index(start) & inc$mon <= month_index(end),
  "Not after the report's own date" = is.na(inc$date) | !inc$day_dated | inc$date <= inc$report_date,
  "Area given" = !is.na(inc$area),
  "Not a non-conflict actor" = inc$perpetrator_type != "non_conflict_actor"
)
names(msteps)[4] <- paste(area_word, "given")
keep <- rep(TRUE, nrow(inc))
funnel_mon <- list()
for (s in names(msteps)) {
  keep <- keep & coalesce(msteps[[s]], FALSE)
  funnel_mon[[s]] <- sum(keep)
}
kept_mon <- inc[keep, ]

# ---- 2. Events --------------------------------------------------------------------

# Settlement names compared without case, punctuation or words like "city"
place_key <- function(x) {
  x <- str_to_lower(coalesce(x, ""))
  x <- str_remove_all(x, "\\b(city|town|village|settlement|oblast|district|raion|governorate|camp)\\b")
  str_remove_all(x, "[^a-z]")
}
# The most common value other than the one meaning "not known"
modal <- function(x, unknown) {
  y <- x[!is.na(x) & x != unknown]
  if (length(y) == 0) unknown else names(sort(table(y), decreasing = TRUE))[1]
}
union_list <- function(x) {
  y <- sort(unique(unlist(str_split(na.omit(x), ";\\s*"))))
  y <- y[y != ""]
  if (length(y) == 0) NA_character_ else paste(y, collapse = "; ")
}
max_or_na <- function(x) if (all(is.na(x))) NA_real_ else max(x, na.rm = TRUE)
# Reports often give different figures for the same attack, and split them
# differently between health workers, patients and others. So the people killed
# (or injured) are totalled within each report, and the card shows the range of
# those totals across the reports that give a number.
range_by_report <- function(rw, ...) {
  v <- cbind(...)
  tot <- vapply(split(seq_along(rw), rw), function(ix) {
    x <- v[ix, , drop = FALSE]
    if (all(is.na(x))) NA_real_ else sum(x, na.rm = TRUE)
  }, 0)
  tot <- tot[!is.na(tot)]
  if (length(tot) == 0) NA_character_ else if (min(tot) == max(tot)) format(min(tot)) else
    paste0(min(tot), "-", max(tot))
}
# How many reports give each statement of intent, other than "not stated"
intent_counts <- function(rw, x) {
  d <- unique(data.frame(rw, x))
  d <- d[d$x != "not_stated", ]
  if (nrow(d) == 0) return(NA_character_)
  n <- sort(table(d$x), decreasing = TRUE)
  paste0(names(n), " (", as.vector(n), ifelse(as.vector(n) == 1, " report", " reports"), ")", collapse = "; ")
}

# `t` is the day number (day level) or the month number (month level)
build_events <- function(kept, level) {
  kept <- kept |>
    mutate(place = place_key(settlement), t = if (level == "day") as.numeric(date) else mon)
  named <- filter(kept, place != "")
  unnamed <- filter(kept, place == "")
  unnamed_alone <- anti_join(unnamed, distinct(named, t, area), by = c("t", "area"))

  bind_rows(named, unnamed_alone) |>
    mutate(ii = str_detect(coalesce(source, ""), "Insecurity Insight")) |>
    arrange(report_date, rw_id, incident_k) |>
    group_by(t, area, place) |>
    summarise(
      n_events = max(table(rw_id)),          # the most incidents one report lists for this attack
      n_reports = n_distinct(rw_id),
      n_reports_ii = n_distinct(rw_id[ii]),  # reports from Insecurity Insight itself
      other_source = any(!ii),
      any_day = any(day_dated),
      date = if (level == "day") first(date) else as.Date(NA),
      first_report = min(report_date),
      first_report_other = if (any(!ii)) min(report_date[!ii]) else as.Date(NA),
      first_rw_id = first(rw_id),
      first_url = first(url),
      first_source = first(source),
      settlement = first(settlement),
      facility = first(facility_name),
      facility_type = modal(facility_type, "none"),
      targets = union_list(targets),
      facility_harm = modal(facility_harm, "none_or_unclear"),
      weapon = modal(weapon, "not_stated"),
      perpetrator = modal(perpetrator_type, "not_stated"),
      perpetrator_name = modal(perpetrator_name, ""),
      any_reported = any(certainty == "reported"),
      summary = first(summary),
      # Details combined over every report of the attack: yes if any report says so
      across(c(m_destroyed, m_damaged, m_in_facility, m_near, m_entry, m_occupation, m_transport, m_supplies,
               m_hw_killed, m_hw_injured, m_hw_kidnapped, m_hw_arrested, m_ems, m_children, m_utilities),
             any),
      m_perp = modal(m_perp, "unknown"),
      m_weapon = modal(m_weapon, "unknown"),
      # before the counts below are reduced to one value per event
      killed = range_by_report(rw_id, hw_killed, patients_killed, others_killed),
      injured = range_by_report(rw_id, hw_injured, patients_injured, others_injured),
      across(c(hw_killed, hw_injured, hw_kidnapped, hw_arrested, patients_killed, patients_injured,
               others_killed, others_injured, transport_n, days_out_of_service), max_or_na),
      any_death = case_when(any(any_death == "yes") ~ "yes", any(any_death == "no") ~ "no", TRUE ~ "not_stated"),
      intent_reports = intent_counts(rw_id, intent_as_reported),   # before intent_as_reported is reduced
      intent_as_reported = modal(intent_as_reported, "not_stated"),
      intent_signs = union_list(intent_signs),
      service_impact = modal(service_impact, "not_stated"),
      .groups = "drop"
    ) |>
    uncount(n_events, .id = "copy") |>
    arrange(t, area, place, copy) |>
    mutate(event_id = row_number(),
           days_to_report = if (level == "day") as.numeric(first_report - date) else NA_real_)
}

events <- build_events(kept_day, "day")
mevents <- build_events(kept_mon, "month")

# ---- 3. Matching ------------------------------------------------------------------

# Pairs within the window, closest dates first; each event and SHCC incident used once
greedy_match <- function(ev, sh, window, shift = 0, by_area = TRUE) {
  e <- transmute(ev, event_id, area, d = t + shift)
  s <- transmute(sh, s_idx, s_area = area, s_t = t)
  cand <- if (by_area) {
    inner_join(e, s, by = c("area" = "s_area"), relationship = "many-to-many")
  } else {
    cross_join(e, s)
  }
  cand <- cand |>
    mutate(gap = s_t - d) |>
    filter(abs(gap) <= window) |>
    arrange(abs(gap), event_id, s_idx)
  if (nrow(cand) == 0 || nrow(ev) == 0) return(tibble(event_id = integer(), s_idx = integer(), gap = numeric()))
  e_used <- logical(max(ev$event_id))
  s_used <- logical(max(sh$s_idx))
  take <- logical(nrow(cand))
  for (i in seq_len(nrow(cand))) {
    a <- cand$event_id[i]
    b <- cand$s_idx[i]
    if (!e_used[a] && !s_used[b]) {
      take[i] <- TRUE
      e_used[a] <- TRUE
      s_used[b] <- TRUE
    }
  }
  cand[take, c("event_id", "s_idx", "gap")]
}

shcc_day <- mutate(shcc, t = as.numeric(date))
shcc_mon <- mutate(shcc, t = mon, in_period = mon >= month_index(start) & mon <= month_index(end))
shcc_known <- filter(shcc_day, !is.na(area))
shcc_noinfo <- filter(shcc_day, is.na(area))
mshcc_known <- filter(shcc_mon, !is.na(area))
mshcc_noinfo <- filter(shcc_mon, is.na(area))

# Unmatched events with a matched event in the same settlement one day apart
repeats_of <- function(ev, matched_ids) {
  m <- ev |> filter(event_id %in% matched_ids, place != "") |> select(area, place, m_t = t)
  ev |>
    filter(!event_id %in% matched_ids, place != "") |>
    inner_join(m, by = c("area", "place"), relationship = "many-to-many") |>
    filter(abs(t - m_t) <= 1) |>
    distinct(event_id) |>
    pull(event_id)
}

# Match rates for one window and one shift of the event dates
rates <- function(ev, known, noinfo, window, shift = 0, with_repeats = TRUE) {
  m <- greedy_match(ev, known, window, shift)
  rep <- if (with_repeats) repeats_of(ev, m$event_id) else integer()
  rest <- filter(ev, !event_id %in% c(m$event_id, rep))
  m2 <- greedy_match(rest, noinfo, window, shift, by_area = FALSE)
  tibble(
    events_matched = nrow(m),
    events_repeat = length(rep),
    events_possible = nrow(m2),
    shcc_matched = sum(known$in_period[match(m$s_idx, known$s_idx)])
  )
}

match_rows <- function(level, ev, known, noinfo, wins, shs, with_repeats) {
  n_ev <- nrow(ev)
  n_known <- sum(known$in_period)
  bind_rows(lapply(wins, function(w) {
    obs <- rates(ev, known, noinfo, w, 0, with_repeats)
    chance <- bind_rows(lapply(shs, \(s) rates(ev, known, noinfo, w, s, with_repeats))) |>
      summarise(across(everything(), mean))
    tibble(
      level = level,
      window = w,
      window_unit = if (level == "day") "days" else "months",
      events = n_ev,
      events_matched = obs$events_matched,
      share_events_matched = obs$events_matched / n_ev,
      chance_share_events_matched = chance$events_matched / n_ev,
      events_likely_repeat = obs$events_repeat,
      events_possibly_in_shcc = obs$events_possible,
      events_not_found = n_ev - obs$events_matched - obs$events_repeat - obs$events_possible,
      shcc_with_area = n_known,
      shcc_matched = obs$shcc_matched,
      share_shcc_matched = obs$shcc_matched / n_known,
      chance_share_shcc_matched = chance$shcc_matched / n_known,
      matched_beyond_chance = obs$events_matched - chance$events_matched
    )
  }))
}

match_table <- bind_rows(
  match_rows("day", events, shcc_known, shcc_noinfo, windows, shifts, TRUE),
  match_rows("month", mevents, mshcc_known, mshcc_noinfo, 0, month_shifts, FALSE)
)

# Event-level result at the main window
status_of <- function(ev, m, rep, m2) {
  ev |>
    left_join(m |> left_join(select(shcc, s_idx, sind_id, entered, published), by = "s_idx") |> select(-gap),
              by = "event_id") |>
    left_join(m2 |> transmute(event_id, possible_sind_id = shcc$sind_id[match(s_idx, shcc$s_idx)]),
              by = "event_id") |>
    mutate(shcc_status = case_when(!is.na(sind_id) ~ "matched",
                                   event_id %in% rep ~ "likely repeat of a matched attack",
                                   !is.na(possible_sind_id) ~ "possibly in SHCC (no area)",
                                   TRUE ~ "not found in SHCC"))
}
m_main <- greedy_match(events, shcc_known, main_window)
rep_main <- repeats_of(events, m_main$event_id)
m_main2 <- greedy_match(filter(events, !event_id %in% c(m_main$event_id, rep_main)), shcc_noinfo, main_window,
                        by_area = FALSE)
events_out <- status_of(events, m_main, rep_main, m_main2) |>
  mutate(days_report_to_entry = as.numeric(entered - first_report),
         days_report_to_published = as.numeric(published - first_report))

mm_main <- greedy_match(mevents, mshcc_known, 0)
mm_main2 <- greedy_match(filter(mevents, !event_id %in% mm_main$event_id), mshcc_noinfo, 0, by_area = FALSE)
mevents_out <- status_of(mevents, mm_main, integer(), mm_main2)

# ---- 4. By area, month and source -------------------------------------------------

# Matches expected by coincidence, by a grouping of the events
chance_by <- function(ev, known, shs, window, group) {
  bind_rows(lapply(shs, function(s) {
    m <- greedy_match(ev, known, window, s)
    ev |> filter(event_id %in% m$event_id) |> count({{ group }}, name = "matched")
  })) |>
    group_by({{ group }}) |>
    summarise(chance_matched = sum(matched) / length(shs), .groups = "drop")
}

# Insecurity Insight posts its own updates on ReliefWeb, so some attacks reach
# ReliefWeb through the organisation that compiles SHCC
by_source <- events_out |>
  mutate(group = if_else(other_source, "Also reported by another organisation",
                         "Reported on ReliefWeb only by Insecurity Insight")) |>
  group_by(group, other_source) |>
  summarise(events = n(), matched = sum(shcc_status == "matched"),
            repeats = sum(shcc_status == "likely repeat of a matched attack"),
            possibly = sum(shcc_status == "possibly in SHCC (no area)"),
            not_found = sum(shcc_status == "not found in SHCC"),
            median_days_to_report = median(days_to_report), .groups = "drop") |>
  left_join(chance_by(events, shcc_known, shifts, main_window, other_source), by = "other_source") |>
  mutate(chance_matched = coalesce(chance_matched, 0),
         share_matched = matched / events, chance_share = chance_matched / events) |>
  select(-other_source)

by_area <- events_out |>
  group_by(area) |>
  summarise(events = n(), matched = sum(shcc_status == "matched"),
            not_found = sum(shcc_status == "not found in SHCC"), .groups = "drop") |>
  full_join(shcc_known |> filter(in_period) |> count(area, name = "shcc"), by = "area") |>
  left_join(chance_by(events, shcc_known, shifts, main_window, area), by = "area") |>
  full_join(mevents_out |> group_by(area) |>
              summarise(month_events = n(), month_matched = sum(shcc_status == "matched"), .groups = "drop"),
            by = "area") |>
  left_join(chance_by(mevents, mshcc_known, month_shifts, 0, area) |> rename(month_chance_matched = chance_matched),
            by = "area") |>
  mutate(across(c(events, matched, not_found, shcc, chance_matched, month_events, month_matched,
                  month_chance_matched), \(x) coalesce(x, 0)),
         share_matched = if_else(events > 0, matched / events, NA_real_),
         chance_share = if_else(events > 0, chance_matched / events, NA_real_)) |>
  arrange(desc(shcc + events + month_events))

months <- month_label(month_index(start):month_index(end))
by_month <- tibble(month = months) |>
  left_join(events_out |> count(month = format(date, "%Y-%m"), name = "model_events"), by = "month") |>
  left_join(events_out |> filter(shcc_status == "matched") |>
              count(month = format(date, "%Y-%m"), name = "model_events_matched"), by = "month") |>
  left_join(mevents_out |> count(month = month_label(t), name = "model_events_month_level"), by = "month") |>
  left_join(mevents_out |> filter(shcc_status == "matched") |>
              count(month = month_label(t), name = "model_events_month_level_matched"), by = "month") |>
  left_join(shcc_day |> filter(in_period) |> count(month = format(date, "%Y-%m"), name = "shcc_incidents"),
            by = "month") |>
  left_join(shcc_known |> filter(in_period) |> count(month = format(date, "%Y-%m"), name = "shcc_with_area"),
            by = "month") |>
  mutate(across(-month, \(x) coalesce(x, 0L)))

# ---- 5. Fields: the model's coding beside SHCC's, for the same attacks ---------------

fields <- tribble(
  ~field, ~label, ~shcc_column, ~kind,
  "perp", "Who did it (state, non-state, multiple)", "Reported Perpetrator", "group",
  "weapon", "Weapon (explosive, firearms, other or none)", "Weapon Carried/Used", "group",
  "in_facility", "Attack at a health facility", "Location of Incident: Health Building", "yes_no",
  "near", "Facility hit by an attack nearby", "Vicinity of Health Facility Affected", "yes_no",
  "damaged", "Facility damaged or destroyed", "Health Facilities Reporting Damaged or Destruction", "yes_no",
  "destroyed", "Facility destroyed", "Health Facilities Reporting Destruction", "yes_no",
  "entry", "Armed entry into a facility", "Forceful Entry into Health Facility", "yes_no",
  "occupation", "Facility occupied", "Occupation of Health Facility", "yes_no",
  "transport", "Ambulance or health transport hit or taken", "Health Transportation Destroyed, Damaged, Stolen", "yes_no",
  "supplies", "Supplies looted (model); access to medicines affected (SHCC)",
  "Affects Access to Medicines, Vaccines And Other Health Products", "yes_no",
  "hw_killed", "Health workers killed", "Health Workers Killed", "yes_no",
  "hw_injured", "Health workers injured", "Health Workers Injured", "yes_no",
  "hw_kidnapped", "Health workers kidnapped", "Health Workers Kidnapped", "yes_no",
  "hw_arrested", "Health workers arrested", "Health Workers Arrested", "yes_no",
  "ems", "Emergency medical services attacked", "Attacks on Emergency Medical Services", "yes_no",
  "children", "Children's or women's health services hit", "Children's / Women's Health Services; Children's Hospitals", "yes_no",
  "utilities", "Hospital power, water or heating hit", "Hospital Utilities Affected", "yes_no"
)

pair_up <- function(m, ev) {
  m |>
    left_join(ev |> select(event_id, starts_with("m_")), by = "event_id") |>
    left_join(select(shcc, starts_with("s_")), by = "s_idx")
}
compare_fields <- function(pairs) {
  bind_rows(lapply(seq_len(nrow(fields)), function(i) {
    f <- fields[i, ]
    m <- pairs[[paste0("m_", f$field)]]
    s <- pairs[[paste0("s_", f$field)]]
    if (f$kind == "group") {
      both <- m != "unknown" & s != "unknown"
      tibble(field = f$field, pairs = length(m), compared = sum(both),
             model_yes = sum(m != "unknown"), shcc_yes = sum(s != "unknown"), both_yes = NA_integer_,
             agree = sum(m[both] == s[both]))
    } else {
      tibble(field = f$field, pairs = length(m), compared = length(m),
             model_yes = sum(m), shcc_yes = sum(s), both_yes = sum(m & s), agree = sum(m == s))
    }
  }))
}
# Agreement overall; and, for yes-or-no details, the share of SHCC's "yes" that the
# model also found and the share of the model's "yes" that SHCC also has. Both are
# set beside the same measures for the pairs that the moved dates produce (coincidence).
field_rows <- function(level, m, ev, chance_matches) {
  obs <- compare_fields(pair_up(m, ev))
  chance <- bind_rows(lapply(chance_matches, \(cm) compare_fields(pair_up(cm, ev)))) |>
    group_by(field) |>
    summarise(chance_pairs = mean(pairs),
              chance_agreement = if (sum(compared) > 0) sum(agree) / sum(compared) else NA_real_,
              chance_share_of_shcc_found = if (sum(shcc_yes) > 0) sum(both_yes) / sum(shcc_yes) else NA_real_,
              chance_share_of_model_in_shcc = if (sum(model_yes) > 0) sum(both_yes) / sum(model_yes) else NA_real_,
              .groups = "drop")
  fields |>
    left_join(obs, by = "field") |>
    left_join(chance, by = "field") |>
    mutate(level = level,
           agreement = if_else(compared > 0, agree / compared, NA_real_),
           share_of_shcc_found = if_else(shcc_yes > 0, both_yes / shcc_yes, NA_real_),
           share_of_model_in_shcc = if_else(model_yes > 0, both_yes / model_yes, NA_real_)) |>
    select(level, field, label, shcc_column, kind, pairs, compared, model_says = model_yes, shcc_says = shcc_yes,
           both_say = both_yes, agree, agreement, chance_agreement, share_of_shcc_found, chance_share_of_shcc_found,
           share_of_model_in_shcc, chance_share_of_model_in_shcc, chance_pairs)
}
field_table <- bind_rows(
  field_rows("day", m_main, events_out, lapply(shifts, \(s) greedy_match(events, shcc_known, main_window, s))),
  field_rows("month", mm_main, mevents_out, lapply(month_shifts, \(s) greedy_match(mevents, mshcc_known, 0, s)))
)

# ---- 6. Profile and response details ------------------------------------------------

# Every attack once: the day-level events, then the month-level events that hold no
# incident dated to the day (day-level events keep attacks on the same town on
# different days apart; month-level events would merge them)
all_events <- bind_rows(
  events_out |> mutate(level = "day", month = format(date, "%Y-%m")),
  mevents_out |> filter(!any_day) |> mutate(level = "month", month = month_label(t), event_id = row_number())
)

profile <- bind_rows(lapply(seq_len(nrow(fields)), function(i) {
  f <- fields[i, ]
  m <- all_events[[paste0("m_", f$field)]]
  s <- filter(shcc_mon, in_period)[[paste0("s_", f$field)]]
  if (f$kind == "group") {
    lv <- c("state", "non_state", "multiple", "explosive", "firearms", "other_or_none", "unknown")
    lv <- lv[lv %in% c(m, s)]
    tibble(field = f$field, value = lv, label = paste0(f$label, ": ", lv),
           model_events = length(m), model_share = sapply(lv, \(v) mean(m == v)),
           shcc_incidents = length(s), shcc_share = sapply(lv, \(v) mean(s == v)))
  } else {
    tibble(field = f$field, value = "yes", label = f$label, model_events = length(m), model_share = mean(m),
           shcc_incidents = length(s), shcc_share = mean(s))
  }
}))

# What responders need that the public SHCC file does not hold
share <- function(x) if (length(x) == 0) NA_real_ else mean(x)
has_sign <- function(x, sign) str_detect(coalesce(x, ""), sign)
response_rows <- function(ev) {
  tibble(
    events = nrow(ev),
    death_stated = sum(ev$any_death != "not_stated"),
    anyone_killed = sum(ev$any_death == "yes"),
    patients_killed_stated = sum(!is.na(ev$patients_killed)),
    others_killed_stated = sum(!is.na(ev$others_killed)),
    who_did_it_named = sum(ev$m_perp != "unknown"),
    weapon_named = sum(ev$m_weapon != "unknown"),
    intent_reported = sum(ev$intent_as_reported != "not_stated"),
    reported_deliberate = sum(ev$intent_as_reported == "deliberate"),
    reported_unintentional = sum(ev$intent_as_reported == "unintentional"),
    any_intent_sign = sum(!is.na(ev$intent_signs)),
    direct_hit = sum(has_sign(ev$intent_signs, "direct_hit")),
    repeat_strike = sum(has_sign(ev$intent_signs, "repeat_strike")),
    double_tap = sum(has_sign(ev$intent_signs, "double_tap")),
    marked_or_notified = sum(has_sign(ev$intent_signs, "marked_or_notified")),
    precision_weapon = sum(has_sign(ev$intent_signs, "precision_weapon")),
    military_use_claimed = sum(has_sign(ev$intent_signs, "military_use_claimed")),
    warning_given = sum(has_sign(ev$intent_signs, "warning_given")),
    service_impact_stated = sum(ev$service_impact != "not_stated"),
    closed_or_suspended = sum(ev$service_impact %in% c("closed", "partly_suspended")),
    patients_moved = sum(ev$service_impact == "evacuated_or_patients_moved"),
    days_out_stated = sum(!is.na(ev$days_out_of_service))
  )
}
response <- response_rows(all_events) |>
  pivot_longer(everything(), names_to = "measure", values_to = "events_with") |>
  mutate(share = events_with / nrow(all_events),
         in_public_shcc_file = case_when(
           measure %in% c("who_did_it_named", "weapon_named") ~ "yes",
           measure %in% c("events") ~ "",
           TRUE ~ "no"))

# The force each event is attributed to, in one spelling, for the record of each force
force_name <- function(name, type) {
  n <- str_to_lower(coalesce(name, ""))
  case_when(
    str_detect(n, "russia") ~ "Russian forces",
    str_detect(n, "turk") ~ "Turkish forces",
    str_detect(n, "syrian (regime|government|arab army|forces)|government of syria|regime") ~ "Syrian government forces",
    str_detect(n, "islamic state|isis|isil|daesh") ~ "Islamic State",
    str_detect(n, "\\bsdf\\b|syrian democratic") ~ "Syrian Democratic Forces",
    str_detect(n, "tahrir|\\bhts\\b") ~ "Hay'at Tahrir al-Sham",
    str_detect(n, "\\bpkk\\b|kurdistan workers") ~ "PKK",
    str_detect(n, "israel") ~ "Israeli forces",
    str_detect(n, "ukrain") ~ "Ukrainian forces",
    n != "" ~ str_to_title(name),
    type == "unknown" ~ "Not stated",
    TRUE ~ paste0("Unnamed (", str_replace(type, "_", "-"), ")")
  )
}
forces <- all_events |>
  mutate(force = force_name(perpetrator_name, m_perp)) |>
  group_by(force) |>
  group_modify(\(d, k) response_rows(d)) |>
  ungroup() |>
  arrange(desc(events))

# ---- 7. Timeliness ------------------------------------------------------------------

shcc_lag <- shcc |> filter(format(date, "%Y") == as.character(year)) |> mutate(lag = as.numeric(entered - date))
matched_ev <- filter(events_out, shcc_status == "matched")
q <- function(x, p) if (all(is.na(x))) NA_real_ else unname(quantile(x, p, na.rm = TRUE, type = 1))
med <- function(x) if (all(is.na(x))) NA_real_ else median(x, na.rm = TRUE)
lag_row <- function(measure, x) {
  tibble(measure = measure, n = sum(!is.na(x)), median_days = med(x), p25_days = q(x, .25), p75_days = q(x, .75))
}
timeliness <- bind_rows(
  lag_row("Attack to first ReliefWeb report (model events)", events_out$days_to_report),
  lag_row(sprintf("Attack to SHCC entry (SHCC %d incidents)", year), shcc_lag$lag),
  lag_row("Attack to SHCC entry (matched events)", as.numeric(matched_ev$entered - matched_ev$date)),
  lag_row("First ReliefWeb report to SHCC entry (matched events)", matched_ev$days_report_to_entry),
  lag_row("First ReliefWeb report to first HDX release (matched events)", matched_ev$days_report_to_published)
) |>
  mutate(share_reported_within_7_days = c(share(events_out$days_to_report <= 7),
                                          mean(shcc_lag$lag <= 7, na.rm = TRUE), NA, NA, NA))

# ---- 8. Checks (Ukraine) -----------------------------------------------------------

hand_check <- NULL
totals_check <- NULL
if (cty$iso3 == "ukr" && year == 2022) {
  hand <- read_excel("../hand-coding/data/processed/hand_codes_20.xlsx") |>
    mutate(rw_id = as.character(rw_id)) |>
    select(rw_id, date, source, title, code_hand)
  first_run_file <- max(list.files("../hand-coding/data/processed/llm_runs", pattern = "^sample20_\\d{8}_\\d{6}\\.csv$",
                             full.names = TRUE))
  first_run <- read_csv(first_run_file, show_col_types = FALSE, col_types = cols(rw_id = "c")) |>
    select(rw_id, code_first_run = code_llm)
  hand_check <- hand |>
    left_join(first_run, by = "rw_id") |>
    left_join(select(coded, rw_id, code_now = attack_hc, reason_now = reason, n_incidents), by = "rw_id")

  # WHO totals of attacks on health care: model and text pattern, in the reports both read
  pattern_totals <- read_csv("data/processed/reliefweb_quoted_totals.csv", show_col_types = FALSE,
                             col_types = cols(rw_id = "c")) |>
    filter(organisation == "WHO", measure == "attacks on health care", rw_id %in% coded$rw_id) |>
    group_by(rw_id) |>
    summarise(count_pattern = max(count), .groups = "drop")
  model_totals <- totals |>
    filter(organisation == "WHO", measure == "attacks_on_health_care") |>
    filter(if ("country" %in% names(totals)) str_to_lower(country) %in% str_to_lower(cty$name) else TRUE) |>
    group_by(rw_id) |>
    summarise(count_model = max(count), .groups = "drop")
  totals_check <- full_join(pattern_totals, model_totals, by = "rw_id") |>
    left_join(select(rw, rw_id, report_date, url), by = "rw_id") |>
    mutate(agreement = case_when(is.na(count_pattern) ~ "model only",
                                 is.na(count_model) ~ "pattern only",
                                 count_pattern == count_model ~ "same count",
                                 TRUE ~ "different count")) |>
    arrange(report_date)
}

# ---- Funnel -------------------------------------------------------------------------

funnel <- bind_rows(
  tibble(step = c("Reports sent to the model", "Reports coded (a valid answer)",
                  "Reports coded yes (a specific attack)"),
         n = c(nrow(reports), nrow(coded), length(yes_ids)), unit = "reports", level = ""),
  tibble(step = names(funnel_inc), n = unlist(funnel_inc), unit = "incidents", level = "day"),
  tibble(step = "Events after removing repeats", n = nrow(events), unit = "events", level = "day"),
  tibble(step = names(funnel_mon), n = unlist(funnel_mon), unit = "incidents", level = "month"),
  tibble(step = "Events after removing repeats", n = nrow(mevents), unit = "events", level = "month")
) |> mutate(run_id = run_id)

# ---- Write --------------------------------------------------------------------------

out <- function(x, name) write_csv(x, file.path(out_dir, name), na = "")
out(funnel, "llm_funnel.csv")
out(match_table, "llm_match.csv")
out(by_month, "llm_by_month.csv")
out(by_area, "llm_by_area.csv")
out(by_source, "llm_by_source.csv")
out(timeliness, "llm_timeliness.csv")
out(field_table, "llm_fields.csv")
out(profile, "llm_profile.csv")
out(response, "llm_response.csv")
out(forces, "llm_forces.csv")
if (!is.null(hand_check)) out(hand_check, "llm_hand_code_check.csv")
if (!is.null(totals_check)) out(totals_check, "llm_totals_check.csv")

card_cols <- c("level", "event_id", "date", "month", "area", "settlement", "facility", "facility_type", "targets",
               "facility_harm", "weapon", "perpetrator", "perpetrator_name", "any_death", "killed", "injured", "hw_killed", "hw_injured",
               "hw_kidnapped", "hw_arrested", "patients_killed", "patients_injured", "others_killed",
               "others_injured", "transport_n", "intent_as_reported", "intent_reports", "intent_signs", "service_impact",
               "days_out_of_service", "any_reported", "summary", "n_reports", "n_reports_ii", "other_source",
               "first_report", "first_report_other", "days_to_report", "first_rw_id", "first_source", "first_url",
               "shcc_status", "sind_id", "possible_sind_id", "days_report_to_entry", "days_report_to_published")
event_cards <- all_events |>
  mutate(force = force_name(perpetrator_name, m_perp)) |>
  select(any_of(c(card_cols[1:12], "force", card_cols[-(1:12)])))
write_csv(event_cards, sprintf("data/processed/llm_events_%s_%d.csv", cty$iso3, year), na = "")

# A working sheet that sets each match beside the SHCC event description, where
# a release holds them (Ukraine: the February 2023 release, R/07). They name no place,
# but say what happened.
dd_file <- file.path(versions_dir(cty), cty$releases$file[cty$releases$key == "dd_2023"])
if (length(dd_file) == 1 && file.exists(dd_file)) {
  dd <- suppressMessages(read_excel(dd_file, sheet = 1, col_types = "text", .name_repair = "unique_quiet")) |>
    filter(!str_detect(ISODate, "^#")) |>
    transmute(shcc_id = eventSindID, shcc_description = eventDescription)
  check <- events_out |>
    mutate(shcc_id = coalesce(sind_id, possible_sind_id)) |>
    left_join(dd, by = "shcc_id") |>
    left_join(transmute(shcc, shcc_id = sind_id, shcc_date = date, shcc_area = area), by = "shcc_id") |>
    transmute(event_id, shcc_status, date, area, settlement, facility, model_summary = summary, first_url,
              shcc_id, shcc_date, shcc_area, shcc_description, same_attack = "", note = "")
  dir.create("output/local", showWarnings = FALSE)
  write_csv(check, sprintf("output/local/match_check_%s_%d.csv", cty$iso3, year), na = "")
  message(sum(!is.na(check$shcc_description)), " of ", sum(!is.na(check$shcc_id)),
          " matched or possible SHCC incidents have a description (output/local/match_check_",
          cty$iso3, "_", year, ".csv)")
}

# ---- Report -------------------------------------------------------------------------

message(cty$name, " ", year, ", run ", run_id)
print(funnel, n = Inf)
print(match_table |> select(level, window, events, events_matched, share_events_matched, chance_share_events_matched,
                            shcc_matched, share_shcc_matched, chance_share_shcc_matched), width = Inf)
print(count(events_out, shcc_status))
print(count(mevents_out, shcc_status))
print(field_table |> select(level, field, pairs, compared, model_says, shcc_says, both_say, agreement, chance_agreement,
                            share_of_shcc_found, chance_share_of_shcc_found), n = Inf, width = Inf)
print(timeliness, width = Inf)
if (!is.null(hand_check)) print(count(hand_check, code_hand, code_first_run, code_now))
if (!is.null(totals_check)) print(count(totals_check, agreement))
