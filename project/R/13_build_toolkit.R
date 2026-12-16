# 13_build_toolkit.R
#
# Builds the Pilot OCHA toolkit page of the website at ../docs/toolkit.html, a
# dashboard: the card maker (docs/js/cardmaker.js, docs/js/toolkit.js), what an
# incident card holds, how the codebooks were made, the release history of the
# SHCC record for each pilot, what the model found in the ReliefWeb reports and how
# it compares with SHCC's coding of the same attacks, the details for response that
# SHCC does not publish, the social media pilot, and how to rerun it for another
# country. Every number on the page is computed here from the files below.
#
# Also writes, for the card maker:
#   ../docs/data/prompt.txt, schema.json   the system prompt and output schema of the pilot runs, as sent
#   ../docs/data/replays.json              six saved pilot answers, played back for visitors without a key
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
#   data/raw/llm_batches/<batch id>_results.jsonl     raw pilot answers, for the replays (not pushed)
#   docs/codebook_extract_v2.md                       the codebook's field tables
#   output/social_ukr_2022/social_view.html           the social media pilot panel (R/17), if run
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
  sprintf("%d of %d (%s; %s probability of agreeing by coincidence)", fu(k, "both_say"), fu(k, "shcc_says"), pct(fu(k, "share_of_shcc_found")),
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

# The cards come from the latest full year's runs (R/09 and R/11 with the year 2025)
card_year <- 2025
events <- bind_rows(lapply(model_pilots, function(iso3) {
  cty <- pilot_of(iso3)
  read_csv(sprintf("data/processed/llm_events_%s_%d.csv", iso3, card_year), show_col_types = FALSE,
           col_types = cols(first_rw_id = "c", sind_id = "c", possible_sind_id = "c", date = "D",
                         killed = "c", injured = "c")) |>
    mutate(iso3 = iso3, country = cty$name)
}))
examples <- tribble(
  ~iso3, ~level, ~date, ~month, ~settlement,
  "ukr", "day", "2025-06-10", NA, "Odesa",
  "ukr", "day", "2025-03-19", NA, "Krasnopillia",
  "ukr", "day", "2025-07-29", NA, "Kamianske",
  "syr", "day", "2025-07-15", NA, "As-Sweida",
  "syr", "day", "2025-07-16", NA, "As-Sweida",
  "syr", "month", NA, "2025-03", "Jableh"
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

# ---- 8. Files for the card maker on the page ---------------------------------------------
# The card maker sends the system prompt and output schema of the pilot runs, word for
# word, and replays saved pilot answers for visitors who have no API key.

data_dir <- "../docs/data"
dir.create(data_dir, showWarnings = FALSE)
run_stem <- function(iso3, year) {
  sub("_batch\\.json$", "", max(list.files("data/processed/llm_runs", full.names = TRUE,
                                           pattern = sprintf("^extract_%s_%d_\\d{8}_\\d{6}_batch\\.json$", iso3, year))))
}
stems <- c(ukr = run_stem("ukr", 2022), syr = run_stem("syr", 2023))
read_text <- function(f) paste(readLines(f, warn = FALSE), collapse = "\n")
prompts <- vapply(stems, \(s) read_text(paste0(s, "_prompt.txt")), "")
schemas <- vapply(stems, \(s) read_text(paste0(s, "_schema.json")), "")
if (length(unique(prompts)) != 1 || length(unique(schemas)) != 1) stop("The pilot runs used different prompts or schemas.")
writeLines(prompts[[1]], file.path(data_dir, "prompt.txt"))
writeLines(schemas[[1]], file.path(data_dir, "schema.json"))
prompt_tokens <- 9232   # cache_creation + cache_read tokens of every pilot request (the system prompt)

# Reports to replay: chosen to show one card, several cards, totals, and a report with no attack
replays <- tribble(
  ~iso3, ~rw_id, ~shows,
  "ukr", "3910053", "One attack, one card",
  "ukr", "3876657", "A long report: seven attacks and two totals",
  "ukr", "3825566", "A situation report that mentions one attack among much else",
  "syr", "4082916", "A short flash update",
  "syr", "4008459", "A human rights report on one strike",
  "syr", "4023430", "No specific attack, but totals"
)
# The raw answers are not in the repository (data/raw/ is not pushed). Without them,
# the replays saved in docs/data/replays.json are kept as they are.
replay_file <- file.path(data_dir, "replays.json")
raw_answers <- sapply(unique(replays$iso3), function(i)
  file.path("data/raw/llm_batches", paste0(fromJSON(paste0(stems[[i]], "_batch.json"))$batch_id, "_results.jsonl")))
if (all(file.exists(raw_answers))) {
  replay_json <- lapply(seq_len(nrow(replays)), function(i) {
    x <- replays[i, ]
    meta_run <- fromJSON(paste0(stems[[x$iso3]], "_batch.json"))
    lines <- readLines(file.path("data/raw/llm_batches", paste0(meta_run$batch_id, "_results.jsonl")), warn = FALSE)
    hit <- lines[str_detect(lines, fixed(paste0('"custom_id":"rw_', x$rw_id, '"')))]
    if (length(hit) != 1) stop("Saved answer not found for ReliefWeb report ", x$rw_id)
    m <- fromJSON(hit, simplifyVector = FALSE)$result$message
    text <- Filter(\(b) b$type == "text", m$content)[[1]]$text
    u <- m$usage
    rep <- read_csv(sprintf("data/processed/reliefweb_%s_2022_2026_reports.csv", x$iso3), show_col_types = FALSE,
                    col_types = cols(rw_id = "c")) |> filter(rw_id == x$rw_id)
    list(id = x$rw_id, shows = x$shows, country = pilot_of(x$iso3)$name, title = rep$title, source = rep$source,
         format = rep$format, date = format(as.Date(rep$date_original)), words = rep$n_words_body, url = rep$url,
         run = meta_run$run_id, model = m$model, output = text,
         usage = list(input_tokens = u$input_tokens, cache_creation_input_tokens = u$cache_creation_input_tokens,
                      cache_read_input_tokens = u$cache_read_input_tokens, output_tokens = u$output_tokens))
  })
  write(toJSON(replay_json, auto_unbox = TRUE, null = "null"), file.path(data_dir, "replays.json"))
} else if (file.exists(replay_file)) {
  message("Raw model answers not found in data/raw/llm_batches/; keeping the saved ", replay_file, ".")
} else {
  stop("Neither the raw model answers (data/raw/llm_batches/) nor ", replay_file, " are there.")
}

# The codebook's fields, from the tables of Parts B and C of the extraction codebook
md_inline <- function(x) {
  esc(x) |> str_replace_all("`([^`]+)`", "<code>\\1</code>") |> str_replace_all("\\*([^*]+)\\*", "<em>\\1</em>")
}
cb_lines <- readLines("docs/codebook_extract_v2.md", warn = FALSE)
part <- NA_character_; group <- NA_character_; cb_rows <- list()
for (l in cb_lines) {
  if (str_starts(l, "## Part B")) part <- "B"
  if (str_starts(l, "## Part C")) { part <- "C"; group <- "Totals quoted in the report" }
  if (str_starts(l, "## Version")) part <- NA_character_
  if (str_starts(l, "### ")) group <- str_remove(l, "^### ")
  if (!is.na(part) && str_detect(l, "^\\| `")) {
    cells <- str_trim(str_split(str_remove_all(l, "^\\||\\|$"), "\\|")[[1]])
    cb_rows[[length(cb_rows) + 1]] <- tibble(part = part, group = group, field = cells[1], values = cells[2],
                                             rule = cells[3], shcc = if (length(cells) >= 4) cells[4] else NA_character_)
  }
}
cb_fields <- bind_rows(cb_rows) |>
  mutate(in_shcc = case_when(part == "C" ~ "totals", str_detect(shcc, "^none") ~ "no", TRUE ~ "yes"))
n_fields <- sum(str_count(cb_fields$field[cb_fields$part == "B"], "`")) / 2
codebook_rows <- paste0(
  '<tr data-group="', esc(cb_fields$group), '" data-shcc="', cb_fields$in_shcc, '" data-text="',
  esc(str_to_lower(paste(cb_fields$field, cb_fields$values, cb_fields$rule, coalesce(cb_fields$shcc, "")))), '">',
  '<th scope="row">', md_inline(cb_fields$field), "</th>",
  "<td>", md_inline(cb_fields$values), "</td>",
  "<td>", md_inline(cb_fields$rule), "</td>",
  "<td>", case_when(cb_fields$in_shcc == "no" ~ '<span class="pill no">Not in the public file</span>',
                    cb_fields$in_shcc == "totals" ~ "–",
                    TRUE ~ md_inline(cb_fields$shcc)), "</td></tr>",
  collapse = "\n")
group_chips <- paste0('<button type="button" aria-pressed="false" data-group="', esc(unique(cb_fields$group)), '">',
                      esc(unique(cb_fields$group)), "</button>", collapse = "")

# What one live call would cost: each pilot report read on its own at standard prices,
# with the system prompt written to the cache on that call
live <- bind_rows(lapply(stems, \(s) read_csv(paste0(s, "_reports.csv"), show_col_types = FALSE,
                                               col_types = cols(rw_id = "c")))) |>
  mutate(cost = (input_tokens * price_input + (cache_write_tokens + cache_read_tokens) * price_cache_write +
                   output_tokens * price_output) / 1e6)
live_q <- quantile(live$cost, c(0.5, 0.9), na.rm = TRUE)

# ---- 9. The social media pilot (R/15 to R/17) ------------------------------------------------

social_file <- "output/social_ukr_2022/social_view.html"
social_view <- if (file.exists(social_file)) read_text(social_file) else paste0(
  '<header class="vh"><p class="kicker">05 · Social media pilot</p>',
  '<h2 id="social-h"><span class="v1">50 Telegram posts, Ukraine 2022</span>Not yet run</h2>',
  '<p class="lede">Run <code>R/15_telegram_pull.R</code>, <code>R/16_code_posts_llm.R</code> and <code>R/17_social_pilot.R</code>, then rebuild this page.</p></header>')
social_sources_file <- "output/social_ukr_2022/social_sources.html"
social_sources <- if (file.exists(social_sources_file)) read_text(social_sources_file) else ""

# ---- Fill the template -----------------------------------------------------------------

style <- str_match(paste(readLines(style_file, warn = FALSE), collapse = "\n"), "(?s)<style>(.*?)</style>")[, 2]
# Live map (R/18 to R/20): the page's script fills these in from data/live/incidents.json;
# the values here show until it runs. The daily job updates only the JSON file.
live_feeds <- nrow(read_csv("data/live_sources.csv", show_col_types = FALSE))
live_json <- "../docs/data/live/incidents.json"
live_updated <- if (file.exists(live_json)) {
  fmt_date(as.Date(substr(fromJSON(live_json)$meta$updated, 1, 10)))
} else "daily"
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
  cards_ukr = cards_ukr, cards_syr = cards_syr, card_year = card_year,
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
  src_cards = paste(gh(sprintf("project/data/processed/llm_events_ukr_%d.csv", card_year)), "·",
                    gh(sprintf("project/data/processed/llm_events_syr_%d.csv", card_year))),
  src_hand = paste(gh("hand-coding/output/metrics_20.csv"), "·", gh("project/output/ukr_2022/llm_hand_code_check.csv",
                                                                    "ukr_2022/llm_hand_code_check.csv")),
  f_codebook = gh("project/docs/codebook_extract_v2.md"), f_screen = gh("project/docs/codebook_screen_v1.md"),
  f_countries = gh("project/R/countries.R"), src_page = gh("project/R/13_build_toolkit.R"),
  src_template = gh("project/R/templates/toolkit.html"),
  codebook_rows = codebook_rows, group_chips = group_chips, n_fields = n_fields,
  prompt_tokens = fmt_n(prompt_tokens),
  live_p50 = sprintf("$%.2f", live_q[[1]]), live_p90 = sprintf("$%.2f", live_q[[2]]),
  social_view = social_view, social_sources = social_sources,
  live_feeds = live_feeds, live_updated = live_updated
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
