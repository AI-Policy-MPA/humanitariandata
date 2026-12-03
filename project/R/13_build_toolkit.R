# 13_build_toolkit.R
#
# Builds the Pilot OCHA toolkit page of the website at ../docs/toolkit.html: what
# an incident card holds, the release history of the SHCC record for each pilot,
# what the model found in the ReliefWeb reports and how it compares with SHCC's
# coding of the same attacks, the details for response that SHCC does not
# publish, which reports can go into the toolkit, and how to rerun it for another
# country. Every number on the page is computed here from the files below.
#
# Inputs
#   R/countries.R                                     pilot settings
#   output/<iso3>_<year>/shcc_*.csv                   release history (R/08), for ukr, syr, pse
#   data/processed/shcc_<iso3>_<year>_incidents.csv   entry dates (R/08)
#   data/raw/hdx_pse/2016-2026-pse-...xlsx            current oPt file, for the Gaza Strip share (R/03)
#   data/processed/llm_runs/extract_<iso3>_<year>_*   model runs (R/09), for ukr and syr
#   output/<iso3>_<year>/llm_*.csv                    match, fields, response, forces (R/11)
#   data/processed/llm_events_<iso3>_<year>.csv       one row per attack found (R/11)
#   ../hand-coding/output/metrics_20.csv                  the check against hand codes
#   R/templates/toolkit.html                          page template; its styles come from
#                                                     R/templates/site.html
#
# Run from the project/ folder, after R/11 for each pilot:
#   Rscript R/13_build_toolkit.R

suppressPackageStartupMessages(library(dplyr))
library(readr)
library(readxl)
library(stringr)
library(tidyr)
suppressPackageStartupMessages(library(jsonlite))
source("R/countries.R")

repo_url <- "https://github.com/AI-Policy-MPA/humanitariandata"
site_url <- "https://ai-policy-mpa.github.io/humanitariandata/"
template_file <- "R/templates/toolkit.html"
style_file <- "R/templates/site.html"
out_file <- "../docs/toolkit.html"
model_pilots <- c("ukr", "syr")          # pilots with a model run
record_pilots <- c("ukr", "syr", "pse")  # pilots with a release history

# Prices per million tokens (as in R/09): batch requests at half price
price_input <- 4.00
price_output <- 20.00
price_cache_write <- 5.00
price_cache_read <- 0.20

fmt_n <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
fmt_date <- function(d) trimws(format(as.Date(d), "%e %b %Y"))
fmt_month <- function(m) format(as.Date(paste0(m, "-01")), "%B %Y")
pct <- function(x) if_else(is.na(x), "–", paste0(round(100 * x), "%"))
esc <- function(x) {
  x |> str_replace_all("&", "&amp;") |> str_replace_all("<", "&lt;") |> str_replace_all(">", "&gt;")
}
gh <- function(path, label = basename(path)) {
  kind <- if (endsWith(path, "/")) "tree" else "blob"
  sprintf('<a href="%s/%s/main/%s"><code>%s</code></a>', repo_url, kind, path, esc(label))
}
pilot_of <- function(iso3) c(list(iso3 = iso3), countries[[iso3]])
pilot_name <- function(iso3) {
  cty <- pilot_of(iso3)
  paste(if (iso3 == "pse") "oPt" else cty$name, cty$year)
}
td <- function(x, num = TRUE) sprintf('<td%s>%s</td>', if (num) ' class="num"' else "", x)
rows_html <- function(cells) paste0("<tr>", cells, "</tr>", collapse = "\n")

needed <- c(file.path(sapply(model_pilots, \(i) pilot_dir(pilot_of(i))), "llm_fields.csv"),
            file.path(sapply(record_pilots, \(i) pilot_dir(pilot_of(i))), "shcc_versions.csv"))
missing <- needed[!file.exists(needed)]
if (length(missing) > 0) stop("Missing: ", paste(missing, collapse = ", "), ". Run R/08 and R/11 first.")

# ---- 1. The record: release history (R/08) -----------------------------------------

record <- bind_rows(lapply(record_pilots, function(iso3) {
  cty <- pilot_of(iso3)
  d <- pilot_dir(cty)
  ver <- read_csv(file.path(d, "shcc_versions.csv"), show_col_types = FALSE)
  tim <- read_csv(file.path(d, "shcc_entry_timing.csv"), show_col_types = FALSE)
  inc <- read_csv(sprintf("data/processed/shcc_%s_%d_incidents.csv", iso3, cty$year), show_col_types = FALSE)
  first_key <- cty$first_release_order[1]
  tibble(
    iso3, pilot = pilot_name(iso3), year = cty$year,
    first_version = str_remove(ver$version[ver$key == first_key], "^v\\. "),
    first_n = ver$incidents[ver$key == first_key],
    now_n = ver$incidents[ver$key == "current"],
    now_posted = ver$posted[ver$key == "current"],
    end_year_share = tim$share_of_current[tim$label == sprintf("31 Dec %d", cty$year)],
    median_lag = median(inc$lag_days, na.rm = TRUE),
    dropped_max = max(ver$ids_not_in_current[ver$key != "current"])
  )
}))
record_rows <- rows_html(paste0(
  '<th scope="row">', record$pilot, "</th>", td(record$first_version, FALSE), td(fmt_n(record$first_n)),
  td(fmt_n(record$now_n)), td(paste0("+", pct(record$now_n / record$first_n - 1))),
  td(pct(record$end_year_share)), td(fmt_n(record$median_lag))))
rec <- function(iso3, col) record[[col]][record$iso3 == iso3]

# Gaza Strip share of the 2023 oPt record (the current file; earlier releases give no area)
pse_file <- current_file(pilot_of("pse"))
to_date <- function(x) {   # ISO text or Excel day numbers, as in R/08
  out <- suppressWarnings(as.Date(substr(x, 1, 10), optional = TRUE))
  num <- suppressWarnings(as.numeric(x))
  use_num <- is.na(out) & !is.na(num)
  out[use_num] <- as.Date(floor(num[use_num]), origin = "1899-12-30")
  out
}
pse_cur <- suppressMessages(read_excel(pse_file, sheet = 1, col_types = "text")) |>
  filter(!str_detect(Date, "^#")) |>
  mutate(d = to_date(Date), area = admin1_pse(`Admin 1`)) |>
  filter(format(d, "%Y") == "2023")
gaza_n <- sum(pse_cur$area %in% "Gaza Strip")
gaza_after_oct7 <- sum(pse_cur$area %in% "Gaza Strip" & pse_cur$d >= as.Date("2023-10-07"))

# ---- 2. The model runs (R/09) and the match (R/11) ----------------------------------

run_of <- function(iso3) {
  cty <- pilot_of(iso3)
  d <- pilot_dir(cty)
  meta_file <- max(list.files("data/processed/llm_runs",
                              pattern = sprintf("^extract_%s_%d_\\d{8}_\\d{6}_batch\\.json$", iso3, cty$year),
                              full.names = TRUE))
  meta <- fromJSON(meta_file)
  rep <- read_csv(sub("_batch\\.json$", "_reports.csv", meta_file), show_col_types = FALSE,
                  col_types = cols(rw_id = "c"))
  cost <- with(rep, (sum(input_tokens) * price_input + sum(cache_write_tokens) * price_cache_write +
                       sum(cache_read_tokens) * price_cache_read + sum(output_tokens) * price_output) / 1e6 * 0.5)
  funnel <- read_csv(file.path(d, "llm_funnel.csv"), show_col_types = FALSE)
  fn <- function(step, lv) funnel$n[funnel$step == step & coalesce(funnel$level, "") == lv]
  match <- read_csv(file.path(d, "llm_match.csv"), show_col_types = FALSE)
  day1 <- filter(match, level == "day", window == 1)
  mon0 <- filter(match, level == "month", window == 0)
  ev <- read_csv(sprintf("data/processed/llm_events_%s_%d.csv", iso3, cty$year), show_col_types = FALSE)
  tibble(
    iso3, pilot = pilot_name(iso3), name = cty$name, year = cty$year, model = meta$model,
    run_date = as.Date(as.POSIXct(substr(meta$created_at, 1, 19), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC"),
                       tz = "America/New_York"), batch_json = sub("^.*/", "", meta_file),
    reports = nrow(rep), yes = sum(rep$attack_hc == "yes", na.rm = TRUE),
    incidents = fn("Incidents the model listed", "day"),
    in_country = fn("In the pilot country", "day"),
    day_dated = fn("Dated to the day", "day"),
    events_day = sum(ev$level == "day"), events_month_only = sum(ev$level == "month"),
    cost = cost, per_1000 = cost / nrow(rep) * 1000,
    day_events = day1$events, day_matched = day1$events_matched, day_share = day1$share_events_matched,
    day_chance = day1$chance_share_events_matched,
    month_events = mon0$events, month_matched = mon0$events_matched, month_share = mon0$share_events_matched,
    month_chance = mon0$chance_share_events_matched,
    shcc_area = mon0$shcc_with_area, shcc_share_day = day1$share_shcc_matched,
    shcc_share_month = mon0$share_shcc_matched
  )
}
runs <- bind_rows(lapply(model_pilots, run_of))
r <- function(iso3, col) runs[[col]][runs$iso3 == iso3]

runs_rows <- rows_html(paste0(
  '<th scope="row">', runs$pilot, "</th>", td(fmt_n(runs$reports)), td(fmt_n(runs$yes)), td(fmt_n(runs$incidents)),
  td(fmt_n(runs$day_dated)), td(fmt_n(runs$events_day)), td(fmt_n(runs$events_month_only)),
  td(sprintf("$%.2f", runs$cost)), td(sprintf("$%.2f", runs$per_1000))))
match_rows <- rows_html(paste0(
  '<th scope="row">', runs$pilot, "</th>",
  td(paste0(runs$day_matched, " of ", runs$day_events)), td(pct(runs$day_share)), td(pct(runs$day_chance)),
  td(paste0(runs$month_matched, " of ", runs$month_events)), td(pct(runs$month_share)), td(pct(runs$month_chance))))

# ---- 3. Fields: the model's coding beside SHCC's ---------------------------------------

fields <- bind_rows(
  read_csv("output/ukr_2022/llm_fields.csv", show_col_types = FALSE) |> filter(level == "day") |> mutate(iso3 = "ukr"),
  read_csv("output/syr_2023/llm_fields.csv", show_col_types = FALSE) |> filter(level == "month") |> mutate(iso3 = "syr")
)
field_cell <- function(f) {
  if (f$kind == "group") {
    if (f$compared == 0) return(c(td("–"), td("–")))
    c(td(sprintf("agree on %d of %d (%s)", f$agree, f$compared, pct(f$agreement))), td(pct(f$chance_agreement)))
  } else {
    if (f$shcc_says == 0) return(c(td(sprintf("SHCC: none; model: %d", f$model_says)), td("–")))
    c(td(sprintf("%d of %d (%s)", f$both_say, f$shcc_says, pct(f$share_of_shcc_found))),
      td(pct(f$chance_share_of_shcc_found)))
  }
}
field_keys <- unique(fields$field)
field_rows <- rows_html(vapply(field_keys, function(k) {
  u <- filter(fields, iso3 == "ukr", field == k)
  s <- filter(fields, iso3 == "syr", field == k)
  paste0('<th scope="row">', esc(u$label), '<br><span class="note">SHCC: ', esc(u$shcc_column), "</span></th>",
         paste(field_cell(u), collapse = ""), paste(field_cell(s), collapse = ""))
}, ""))
fu <- function(k, col) fields[[col]][fields$iso3 == "ukr" & fields$field == k]
fs <- function(k, col) fields[[col]][fields$iso3 == "syr" & fields$field == k]
found_txt <- function(k) {
  sprintf("%d of %d (%s; %s by chance)", fu(k, "both_say"), fu(k, "shcc_says"), pct(fu(k, "share_of_shcc_found")),
          pct(fu(k, "chance_share_of_shcc_found")))
}

# ---- 4. Response details and force records ----------------------------------------------

resp_labels <- tribble(
  ~measure, ~label,
  "death_stated", "Whether anyone was killed (yes or no stated)",
  "anyone_killed", "...of which someone was killed",
  "patients_killed_stated", "Number of patients killed given",
  "others_killed_stated", "Number of others killed given (visitors, people nearby)",
  "who_did_it_named", "Who carried it out",
  "weapon_named", "Weapon",
  "intent_reported", "Intent as the report states it (deliberate, unintentional, disputed)",
  "any_intent_sign", "At least one sign researchers use to judge intent",
  "direct_hit", "...the facility itself was struck",
  "repeat_strike", "...the facility had been struck before",
  "double_tap", "...a second strike hit responders",
  "marked_or_notified", "...the facility was marked or its location notified",
  "precision_weapon", "...a precision weapon is named",
  "military_use_claimed", "...a party claims the facility was used militarily",
  "service_impact_stated", "What happened to care (closed, suspended, patients moved)",
  "days_out_stated", "Days out of service"
)
resp <- bind_rows(lapply(model_pilots, function(iso3) {
  read_csv(file.path(pilot_dir(pilot_of(iso3)), "llm_response.csv"), show_col_types = FALSE) |> mutate(iso3 = iso3)
}))
resp_n <- function(iso3) resp$events_with[resp$iso3 == iso3 & resp$measure == "events"]
resp_rows <- rows_html(vapply(seq_len(nrow(resp_labels)), function(i) {
  m <- resp_labels$measure[i]
  cells <- vapply(model_pilots, function(iso3) {
    x <- resp[resp$iso3 == iso3 & resp$measure == m, ]
    td(sprintf("%d (%s)", x$events_with, pct(x$share)))
  }, "")
  shcc <- resp$in_public_shcc_file[resp$iso3 == "ukr" & resp$measure == m]
  paste0('<th scope="row">', esc(resp_labels$label[i]), "</th>", paste(cells, collapse = ""),
         td(if (shcc == "yes") "yes" else "no", FALSE))
}, ""))

forces <- bind_rows(lapply(model_pilots, function(iso3) {
  read_csv(file.path(pilot_dir(pilot_of(iso3)), "llm_forces.csv"), show_col_types = FALSE) |>
    mutate(pilot = pilot_name(iso3))
}))
force_rows <- rows_html(paste0(
  '<th scope="row">', esc(forces$force), '<br><span class="note">', forces$pilot, "</span></th>",
  td(forces$events), td(forces$any_intent_sign), td(forces$direct_hit), td(forces$repeat_strike),
  td(forces$double_tap), td(forces$marked_or_notified), td(forces$precision_weapon),
  td(forces$military_use_claimed), td(forces$reported_deliberate), td(forces$reported_unintentional)))
fz <- function(force, col, pilot) forces[[col]][forces$force == force & forces$pilot == pilot]

# ---- 5. Example incident cards ------------------------------------------------------------

events <- bind_rows(lapply(model_pilots, function(iso3) {
  cty <- pilot_of(iso3)
  read_csv(sprintf("data/processed/llm_events_%s_%d.csv", iso3, cty$year), show_col_types = FALSE,
           col_types = cols(first_rw_id = "c", sind_id = "c", possible_sind_id = "c", date = "D",
                         killed = "c", injured = "c")) |>
    mutate(iso3 = iso3, country = cty$name)
}))
examples <- tribble(
  ~iso3, ~level, ~date, ~month, ~settlement,
  "ukr", "day", "2022-03-09", NA, "Mariupol",
  "ukr", "day", "2022-04-08", NA, "Derhachi",
  "ukr", "day", "2022-11-23", NA, "Vilniansk",
  "syr", "day", "2023-10-22", NA, "Ariha",
  "syr", "day", "2023-09-20", NA, "Al-Hasakeh",
  "syr", "month", NA, "2023-07", NA
)
sign_label <- c(direct_hit = "the facility itself was struck", repeat_strike = "struck before",
                double_tap = "a second strike on responders", marked_or_notified = "marked or notified",
                precision_weapon = "precision weapon named", military_use_claimed = "a party claims military use",
                warning_given = "a warning was given")
nice <- function(x) str_replace_all(coalesce(x, "not stated"), "_", " ")
# Who was harmed: totals killed and injured (a range where reports differ), and
# which groups the reports name among them
harm_txt <- function(e) {
  pos <- function(x) !is.na(x) && x > 0
  groups <- c(if (pos(e$hw_killed) || pos(e$hw_injured)) "health workers",
              if (pos(e$patients_killed) || pos(e$patients_injured)) "patients",
              if (pos(e$others_killed) || pos(e$others_injured)) "others")
  held <- c(if (pos(e$hw_kidnapped)) paste(e$hw_kidnapped, "health workers kidnapped"),
            if (pos(e$hw_arrested)) paste(e$hw_arrested, "health workers arrested"))
  bits <- c(if (!is.na(e$killed)) paste("killed", str_replace(e$killed, "-", "–")),
            if (!is.na(e$injured)) paste("injured", str_replace(e$injured, "-", "–")))
  out <- if (length(bits) == 0) "no numbers given" else paste(bits, collapse = ", ")
  if (length(groups) > 0) out <- paste0(out, "; among them ", paste(groups, collapse = ", "))
  if (length(held) > 0) out <- paste0(out, "; ", paste(held, collapse = ", "))
  out
}
card_html <- function(e) {
  when <- if (e$level == "day") fmt_date(e$date) else paste(fmt_month(e$month), "(month only)")
  signs <- if (is.na(e$intent_signs)) "none stated" else
    paste(unname(sign_label[str_split(e$intent_signs, ";\\s*")[[1]]]), collapse = "; ")
  transport <- if (str_detect(coalesce(e$targets, ""), "health_transport")) {
    if (is.na(e$transport_n)) "yes" else paste0("yes (", e$transport_n, ")")
  } else "none reported"
  status <- case_when(e$shcc_status == "matched" ~ paste0("matched (SiND ", e$sind_id, ")"),
                      TRUE ~ e$shcc_status)
  dl <- c(
    "Health care attacked" = paste0("yes: ", nice(str_replace_all(e$targets, ";", ","))),
    "Anyone killed" = nice(e$any_death),
    "Who was harmed" = harm_txt(e),
    "Ambulances" = transport,
    "Weapon" = nice(e$weapon),
    "Carried out by" = paste0(e$force, " (", nice(e$perpetrator), ")"),
    "Intent, as reported" = if (is.na(e$intent_reports)) "not stated" else nice(e$intent_reports),
    "Signs of intent stated" = signs,
    "Effect on care" = nice(e$service_impact),
    "SHCC record" = status
  )
  paste0(
    '<article class="card">\n',
    '  <p class="card-when">', esc(when), " · ", esc(coalesce(e$settlement, "place not named")), ", ",
    esc(e$area), " · ", esc(e$country), "</p>\n",
    "  <h3>", esc(coalesce(e$facility, "Health care (facility not named)")), "</h3>\n",
    "  <p>", esc(e$summary), "</p>\n",
    "  <dl>", paste0("<dt>", names(dl), "</dt><dd>", esc(dl), "</dd>", collapse = ""), "</dl>\n",
    '  <p class="note">', e$n_reports, if (e$n_reports == 1) " report" else " reports",
    '; first: <a href="', e$first_url, '">', esc(e$first_source), ", ", fmt_date(e$first_report), "</a>",
    if (e$n_reports > 1) ". Where reports give different figures, the range is shown." else "", "</p>\n",
    "</article>"
  )
}
cards <- vapply(seq_len(nrow(examples)), function(i) {
  x <- examples[i, ]
  e <- events |> filter(iso3 == x$iso3, level == x$level)
  e <- if (x$level == "day") filter(e, date == as.Date(x$date), settlement %in% x$settlement) else
    filter(e, month == x$month, if (is.na(x$settlement)) is.na(settlement) else settlement %in% x$settlement)
  if (nrow(e) == 0) stop("Example card not found: ", paste(x, collapse = " "))
  card_html(e[1, ])
}, "")
cards_ukr <- paste(cards[examples$iso3 == "ukr"], collapse = "\n")
cards_syr <- paste(cards[examples$iso3 == "syr"], collapse = "\n")

# ---- 6. What the model read: report formats ---------------------------------------------

read_reports <- bind_rows(lapply(model_pilots, function(iso3) {
  cty <- pilot_of(iso3)
  meta_file <- max(list.files("data/processed/llm_runs",
                              pattern = sprintf("^extract_%s_%d_\\d{8}_\\d{6}_reports\\.csv$", iso3, cty$year),
                              full.names = TRUE))
  read_csv(meta_file, show_col_types = FALSE, col_types = cols(rw_id = "c")) |>
    select(rw_id, attack_hc) |>
    left_join(read_csv(sprintf("data/processed/reliefweb_%s_2022_2026_reports.csv", iso3), show_col_types = FALSE,
                       col_types = cols(rw_id = "c")) |> select(rw_id, format, n_files, n_words_body),
              by = "rw_id") |>
    mutate(iso3 = iso3)
}))
formats <- read_reports |>
  group_by(format) |>
  summarise(read = n(), yes = sum(attack_hc == "yes", na.rm = TRUE), .groups = "drop") |>
  arrange(desc(yes), desc(read))
format_rows <- rows_html(paste0('<th scope="row">', esc(formats$format), "</th>", td(fmt_n(formats$read)),
                                td(fmt_n(formats$yes))))

# Syria: where the incidents not dated to the day come from
syr_inc <- read_csv(max(list.files("data/processed/llm_runs", pattern = "^extract_syr_2023_\\d{8}_\\d{6}_incidents\\.csv$",
                                   full.names = TRUE)), show_col_types = FALSE, col_types = cols(rw_id = "c")) |>
  left_join(read_csv("data/processed/reliefweb_syr_2022_2026_reports.csv", show_col_types = FALSE,
                     col_types = cols(rw_id = "c")) |> select(rw_id, source), by = "rw_id") |>
  filter(!date_basis %in% c("stated", "worked_out"))

# ---- 7. The check against hand codes ------------------------------------------------

hc <- read_csv("../hand-coding/output/metrics_20.csv", show_col_types = FALSE) |> filter(method == "model")
hand <- read_csv("output/ukr_2022/llm_hand_code_check.csv", show_col_types = FALSE, col_types = cols(rw_id = "c"))

# ---- Fill the template -----------------------------------------------------------------

style <- str_match(paste(readLines(style_file, warn = FALSE), collapse = "\n"), "(?s)<style>(.*?)</style>")[, 2]
values <- list(
  style = style, site_url = site_url, repo_url = repo_url, built_on = fmt_date(Sys.Date()),
  reports_total = fmt_n(sum(runs$reports)),
  cost_total = sprintf("$%.2f", sum(runs$cost)),
  per_1000_all = sprintf("$%.2f", sum(runs$cost) / sum(runs$reports) * 1000),
  events_total = fmt_n(sum(runs$events_day + runs$events_month_only)),
  model = runs$model[1],
  run_date = fmt_date(max(runs$run_date)),
  ukr_reports = fmt_n(r("ukr", "reports")), syr_reports = fmt_n(r("syr", "reports")),
  ukr_events = fmt_n(r("ukr", "events_day")), syr_events = fmt_n(r("syr", "events_day") + r("syr", "events_month_only")),
  syr_day = fmt_n(r("syr", "events_day")), syr_month_only = fmt_n(r("syr", "events_month_only")),
  syr_incidents = fmt_n(r("syr", "incidents")), syr_day_dated = fmt_n(r("syr", "day_dated")),
  syr_yes = fmt_n(r("syr", "yes")),
  ukr_day_share = pct(r("ukr", "day_share")), ukr_day_chance = pct(r("ukr", "day_chance")),
  syr_day_share = pct(r("syr", "day_share")), syr_day_chance = pct(r("syr", "day_chance")),
  syr_day_matched = r("syr", "day_matched"), syr_day_events = r("syr", "day_events"),
  ukr_month_share = pct(r("ukr", "month_share")), ukr_month_chance = pct(r("ukr", "month_chance")),
  syr_month_share = pct(r("syr", "month_share")), syr_month_chance = pct(r("syr", "month_chance")),
  syr_month_matched = r("syr", "month_matched"), syr_month_events = r("syr", "month_events"),
  syr_shcc_area = fmt_n(r("syr", "shcc_area")), syr_shcc_share = pct(r("syr", "shcc_share_month")),
  ukr_shcc_share = pct(r("ukr", "shcc_share_day")),
  record_rows = record_rows, runs_rows = runs_rows, match_rows = match_rows, field_rows = field_rows,
  resp_rows = resp_rows, force_rows = force_rows,
  resp_ukr_n = resp_n("ukr"), resp_syr_n = resp_n("syr"),
  ukr_first_n = fmt_n(rec("ukr", "first_n")), ukr_now_n = fmt_n(rec("ukr", "now_n")),
  syr_first_n = fmt_n(rec("syr", "first_n")), syr_now_n = fmt_n(rec("syr", "now_n")),
  syr_dropped = fmt_n(rec("syr", "dropped_max")),
  pse_first_n = fmt_n(rec("pse", "first_n")), pse_now_n = fmt_n(rec("pse", "now_n")),
  ukr_end_share = pct(rec("ukr", "end_year_share")), syr_end_share = pct(rec("syr", "end_year_share")),
  pse_end_share = pct(rec("pse", "end_year_share")),
  ukr_lag = fmt_n(rec("ukr", "median_lag")), syr_lag = fmt_n(rec("syr", "median_lag")),
  pse_lag = fmt_n(rec("pse", "median_lag")),
  gaza_n = fmt_n(gaza_n), gaza_after = fmt_n(gaza_after_oct7), pse_2023 = fmt_n(nrow(pse_cur)),
  ukr_pairs = fu("hw_killed", "pairs"),
  found_hw_killed = found_txt("hw_killed"), found_hw_injured = found_txt("hw_injured"),
  found_ems = found_txt("ems"), found_children = found_txt("children"), found_damaged = found_txt("damaged"),
  found_in_facility = found_txt("in_facility"),
  ukr_destroyed_shcc = fu("destroyed", "shcc_says"), ukr_destroyed_both = fu("destroyed", "both_say"),
  ukr_destroyed_model = fu("destroyed", "model_says"),
  ukr_perp_named = fu("perp", "model_says"), ukr_perp_agree = pct(fu("perp", "agreement")),
  ukr_perp_chance = pct(fu("perp", "chance_agreement")),
  syr_notday_n = nrow(syr_inc), syr_notday_ii = sum(str_detect(syr_inc$source, "Insecurity Insight")), ukr_weapon_agree = pct(fu("weapon", "agreement")),
  ukr_weapon_chance = pct(fu("weapon", "chance_agreement")),
  syr_pairs = fs("hw_killed", "pairs"),
  ukr_any_sign = pct(resp$share[resp$iso3 == "ukr" & resp$measure == "any_intent_sign"]),
  ukr_service = pct(resp$share[resp$iso3 == "ukr" & resp$measure == "service_impact_stated"]),
  ukr_death_stated = pct(resp$share[resp$iso3 == "ukr" & resp$measure == "death_stated"]),
  ru_events = fz("Russian forces", "events", pilot_name("ukr")),
  ru_signs = fz("Russian forces", "any_intent_sign", pilot_name("ukr")),
  ru_repeat = fz("Russian forces", "repeat_strike", pilot_name("ukr")),
  ru_double = fz("Russian forces", "double_tap", pilot_name("ukr")),
  ru_notified = fz("Russian forces", "marked_or_notified", pilot_name("ukr")),
  hc_acc = sprintf("%.2f", hc$accuracy), hc_prec = sprintf("%.2f", hc$precision),
  hc_rec = sprintf("%.2f", hc$recall), hc_tp = hc$tp, hc_fn = hc$fn, hc_yes = hc$tp + hc$fn,
  hand_agree = sum(hand$code_hand == hand$code_now), hand_n = nrow(hand),
  cards_ukr = cards_ukr, cards_syr = cards_syr,
  format_rows = format_rows, attach_share = pct(mean(read_reports$n_files > 0)),
  words_median = fmt_n(median(read_reports$n_words_body)),
  src_record = paste(gh("project/output/ukr_2022/shcc_versions.csv", "ukr_2022/shcc_versions.csv"), "·",
                     gh("project/output/syr_2023/shcc_versions.csv", "syr_2023/shcc_versions.csv"), "·",
                     gh("project/output/pse_2023/shcc_versions.csv", "pse_2023/shcc_versions.csv"), "·",
                     gh("project/R/08_shcc_versions.R")),
  src_runs = paste(gh("project/data/processed/llm_runs/", "llm_runs/"), "·", gh("project/R/09_code_reports_llm.R")),
  src_match = paste(gh("project/output/ukr_2022/llm_match.csv", "ukr_2022/llm_match.csv"), "·",
                    gh("project/output/syr_2023/llm_match.csv", "syr_2023/llm_match.csv"), "·",
                    gh("project/R/11_match_shcc.R")),
  src_fields = paste(gh("project/output/ukr_2022/llm_fields.csv", "ukr_2022/llm_fields.csv"), "·",
                     gh("project/output/syr_2023/llm_fields.csv", "syr_2023/llm_fields.csv")),
  src_resp = paste(gh("project/output/ukr_2022/llm_response.csv", "ukr_2022/llm_response.csv"), "·",
                   gh("project/output/syr_2023/llm_response.csv", "syr_2023/llm_response.csv"), "·",
                   gh("project/output/ukr_2022/llm_forces.csv", "ukr_2022/llm_forces.csv"), "·",
                   gh("project/output/syr_2023/llm_forces.csv", "syr_2023/llm_forces.csv")),
  src_cards = paste(gh("project/data/processed/llm_events_ukr_2022.csv"), "·",
                    gh("project/data/processed/llm_events_syr_2023.csv")),
  src_hand = paste(gh("hand-coding/output/metrics_20.csv"), "·", gh("project/output/ukr_2022/llm_hand_code_check.csv",
                                                                    "ukr_2022/llm_hand_code_check.csv")),
  f_codebook = gh("project/docs/codebook_extract_v2.md"), f_screen = gh("project/docs/codebook_screen_v1.md"),
  f_countries = gh("project/R/countries.R"), src_page = gh("project/R/13_build_toolkit.R"),
  src_template = gh("project/R/templates/toolkit.html")
)
calc <- list(
  per_report = sum(runs$cost) / sum(runs$reports),
  pilots = transmute(runs, pilot, reports, cost = round(cost, 2), per_1000 = round(per_1000, 2))
)
json <- toJSON(calc, dataframe = "rows", auto_unbox = TRUE, digits = 6) |> str_replace_all(fixed("</"), "<\\/")

html <- paste(readLines(template_file, warn = FALSE), collapse = "\n")
for (k in names(values)) html <- str_replace_all(html, fixed(paste0("{{", k, "}}")), as.character(values[[k]]))
html <- str_replace(html, fixed("{{calc_json}}"), json)
left <- str_extract_all(html, "\\{\\{[a-z0-9_]+\\}\\}")[[1]]
if (length(left) > 0) stop("Unfilled placeholders: ", paste(unique(left), collapse = ", "))

dir.create(dirname(out_file), showWarnings = FALSE)
writeLines(html, out_file)
message("Saved ", normalizePath(out_file), " (", round(file.size(out_file) / 1024), " KB)")
message(sprintf("Reports read: %s; attacks found: %s; cost $%.2f.", sum(runs$reports),
                sum(runs$events_day + runs$events_month_only), sum(runs$cost)))
