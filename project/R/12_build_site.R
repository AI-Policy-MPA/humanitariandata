# 12_build_site.R
#
# Builds the project website (GitHub Pages) at ../docs/index.html, in the
# eight steps of Bardach and Patashnik: the problem and who can act on it, the
# evidence for Ukraine (the release history of the 2022 record, and a model run on
# the 2025 reports), with Syria and the occupied Palestinian territory in brief, the alternatives, criteria and projected outcomes, the
# trade-offs, what OCHA should do, the message for OCHA, and the use of AI.
#
# The policy question, problem statement, Why UN OCHA, alternatives, criteria,
# projected outcomes and limits are read from ../README.md, so the website and the
# README always say the same thing. The page's Use of AI is a shorter version of the
# README's and is written in templates/site.html. Every number on the page is computed here
# from the files below; each figure caption links to its data file and script.
#
# Inputs, in the repository:
#   ../README.md
#   data/processed/reliefweb_ukr_2022_2026_reports.csv  (R/05_reliefweb_combine.R)
#   output/reliefweb_ukr_2022_2026_summary.csv          (R/05_reliefweb_combine.R)
#   data/processed/reliefweb_quoted_totals.csv          (R/10_quoted_totals.R)
#   ../hand-coding/output/ and ../hand-coding/data/processed/   (screening test on 20 hand-coded reports)
# Inputs downloaded or derived by the scripts (not in the repository):
#   data/raw/hdx_ukr/2016-2026-ukr-attacks-on-health-care-incident-data.xlsx  (R/03)
#   data/raw/boundaries/geoBoundaries-UKR-ADM1_simplified.geojson              (R/06)
#   output/ukr_2022/shcc_*.csv and data/processed/shcc_ukr_2022_incidents.csv  (R/08)
# Model run and match to SHCC, in the repository:
#   data/processed/llm_runs/extract_ukr_<year>_<run>_*                         (R/09)
#   output/ukr_<year>/llm_*.csv and data/processed/llm_events_ukr_<year>.csv   (R/11)
#   (2025 for the model run; the 2022 run gives the publication delay and the checks)
#
# Writes ../docs/index.html from R/templates/site.html: {{key}} placeholders
# take the values computed here; the charts and map read the same values as JSON.
# The Pilot OCHA toolkit page (../docs/toolkit.html) is built by R/13_build_toolkit.R.
#
# Run from the project/ folder:
#   Rscript R/12_build_site.R

suppressPackageStartupMessages(library(dplyr))
library(readr)
library(readxl)
library(stringr)
suppressPackageStartupMessages(library(jsonlite))

repo_url <- "https://github.com/AI-Policy-MPA/humanitariandata"
site_url <- "https://ai-policy-mpa.github.io/humanitariandata/"
shcc_file <- "data/raw/hdx_ukr/2016-2026-ukr-attacks-on-health-care-incident-data.xlsx"
boundaries_file <- "data/raw/boundaries/geoBoundaries-UKR-ADM1_simplified.geojson"
template_file <- "R/templates/site.html"
out_file <- "../docs/index.html"
hand_dir <- "../hand-coding"
pilot <- "output/ukr_2022"   # R/08 and R/11 results for 2022: the release history of the record
invasion <- as.Date("2022-02-24")
# The model run shown on the page: the latest full year. Its SHCC record is measured
# from the entry dates in the current file; when each incident was first published
# cannot be measured, because the HDX file is now updated in place.
m_year <- 2025
mpilot <- sprintf("output/ukr_%d", m_year)
m_start <- as.Date(sprintf("%d-01-01", m_year))
m_end <- as.Date(sprintf("%d-12-31", m_year))

needed <- c(shcc_file, boundaries_file, file.path(pilot, "shcc_versions.csv"),
            "data/processed/shcc_ukr_2022_incidents.csv", file.path(pilot, "llm_match.csv"),
            "data/processed/llm_events_ukr_2022.csv", file.path(mpilot, "llm_match.csv"),
            sprintf("data/processed/llm_events_ukr_%d.csv", m_year))
missing <- needed[!file.exists(needed)]
if (length(missing) > 0) {
  stop("Missing: ", paste(missing, collapse = ", "),
       ". Run R/03, R/06, R/07, R/08 and R/11 first (README, Reproducibility).")
}

# Prices per million tokens, as in ../hand-coding/R/03_code_llm.R
price_input <- 4.00
price_output <- 20.00

fmt_n <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
fmt_date <- function(d) trimws(format(as.Date(d), "%e %b %Y"))
pct <- function(x) paste0(round(100 * x), "%")
esc <- function(x) {
  x |> str_replace_all("&", "&amp;") |> str_replace_all("<", "&lt;") |> str_replace_all(">", "&gt;")
}
# Links to files in the repository, for figure captions
gh <- function(path, label = basename(path)) {
  kind <- if (endsWith(path, "/")) "tree" else "blob"   # folders are at /tree/, files at /blob/
  sprintf('<a href="%s/%s/main/%s"><code>%s</code></a>', repo_url, kind, path, esc(label))
}

# ---- README: question, problem, alternatives, criteria -----------------------

readme <- readLines("../README.md", warn = FALSE)

# Markdown inline formatting to HTML: escape first, then code, links, bold, italic
md_inline <- function(x) {
  x <- esc(x)
  x <- str_replace_all(x, "`([^`]+)`", "<code>\\1</code>")
  x <- str_replace_all(x, "\\[([^\\]]+)\\]\\(([^)]+)\\)", '<a href="\\2">\\1</a>')
  x <- str_replace_all(x, "&lt;(https?://[^&]+)&gt;", '<a href="\\1">\\1</a>')
  x <- str_replace_all(x, "\\*\\*([^*]+)\\*\\*", "<strong>\\1</strong>")
  x <- str_replace_all(x, "(?<![*\\w])\\*([^*]+)\\*(?![*\\w])", "<em>\\1</em>")
  x
}
section_lines <- function(heading) {
  start <- which(readme == heading)
  if (length(start) != 1) stop("README has no single '", heading, "' section.")
  rest <- readme[(start + 1):length(readme)]
  end <- which(str_detect(rest, "^## "))[1]
  if (is.na(end)) rest else rest[seq_len(end - 1)]
}
md_table <- function(lines) {
  rows <- lines[str_detect(lines, "^\\|")]
  rows <- rows[!str_detect(rows, "^\\|[-| ]+\\|$")]
  cells <- lapply(rows, \(r) str_trim(str_split(str_remove_all(r, "^\\||\\|$"), "\\|")[[1]]))
  m <- do.call(rbind, cells[-1])
  colnames(m) <- cells[[1]]
  as_tibble(m, .name_repair = "minimal")
}
html_table <- function(df, first_col_header = TRUE) {
  head <- paste0("<tr>", paste0("<th>", md_inline(names(df)), "</th>", collapse = ""), "</tr>")
  body <- vapply(seq_len(nrow(df)), function(i) {
    cells <- vapply(seq_along(df), function(j) {
      tag <- if (j == 1 && first_col_header) "th" else "td"
      sprintf('<%s%s>%s</%s>', tag, if (tag == "th") ' scope="row"' else "", md_inline(df[[j]][i]), tag)
    }, "")
    paste0("<tr>", paste(cells, collapse = ""), "</tr>")
  }, "")
  paste0('<div class="scroll"><table class="text">\n<thead>', head, "</thead>\n<tbody>\n",
         paste(body, collapse = "\n"), "\n</tbody></table></div>")
}
summary_cell <- function(label) {
  str_match(grep(paste0("^\\| \\*\\*", label, "\\*\\*"), readme, value = TRUE),
            paste0("\\| \\*\\*", label, "\\*\\* \\| (.*) \\|$"))[, 2]
}

question <- summary_cell("Policy question")
audience <- summary_cell("Audience")
problem <- section_lines("## Problem Statement")
problem <- problem[nzchar(str_trim(problem))]
problem_html <- paste0("<p>", md_inline(problem), "</p>", collapse = "\n")
alternatives <- md_table(section_lines("## Alternatives"))
names(alternatives)[1] <- ""
criteria <- md_table(section_lines("## Criteria"))
# Projected outcomes: the intro sentence and the table, alternatives by criteria
outcomes_lines <- section_lines("## Projected Outcomes")
outcomes <- md_table(outcomes_lines)
outcomes_intro <- str_trim(outcomes_lines[nzchar(str_trim(outcomes_lines)) & !str_detect(outcomes_lines, "^\\|")])
# Alternatives as cards: letter, name, action and what it addresses. C and E are
# the alternatives the page recommends (do first, and add alongside).
rec_label <- c(C = "Start now", E = "In parallel")
alt_cards <- paste0('<ol class="altcards">\n', paste0(vapply(seq_len(nrow(alternatives)), function(i) {
  key <- alternatives[[1]][i]
  rec <- key %in% names(rec_label)
  tags <- str_trim(str_split(alternatives$Addresses[i], ",")[[1]])
  sprintf('<li class="altcard%s"><span class="altkey">%s</span><div><h3>%s%s</h3><p>%s</p><p class="tags">%s</p></div></li>',
          if (rec) " rec" else "", key, md_inline(alternatives$Alternative[i]),
          if (rec) paste0(' <em>', rec_label[[key]], '</em>') else "",
          md_inline(alternatives$`Action Item`[i]), paste0("<span>", tags, "</span>", collapse = ""))
}, ""), collapse = "\n"), "\n</ol>")
# Criteria as cards: the criterion and the question it asks
crit_cards <- paste0('<div class="critcards">\n', paste0(sprintf(
  '<div><h3>%s</h3><p>%s</p></div>', md_inline(criteria$Criterion), md_inline(criteria$Question)),
  collapse = "\n"), "\n</div>")
# The README numbers its results; the page does not, so drop "(results 4 and 6)" and the like
drop_result_refs <- function(df) mutate(df, across(everything(), \(x) str_remove_all(x, " \\(results? [0-9]+( and [0-9]+)?\\)")))
not_yet <- grep("^\\*\\*Limits\\.\\*\\*", readme, value = TRUE)
if (length(not_yet) != 1) stop("README has no single 'Limits' paragraph.")
why <- section_lines("## Why UN OCHA")
why_html <- paste0("<p><strong>Why OCHA.</strong> ", md_inline(paste(why[nzchar(str_trim(why))], collapse = " ")), "</p>")

# The install and run commands, exactly as in the README
code_block <- function(lines, lang) {
  start <- which(lines == paste0("```", lang))[1]
  if (is.na(start)) stop("README 'Reproducibility' has no ```", lang, " block.")
  end <- start + which(lines[(start + 1):length(lines)] == "```")[1]
  paste(esc(lines[(start + 1):(end - 1)]), collapse = "\n")
}
repro <- section_lines("## Reproducibility")   # the install and run commands
install_code <- code_block(repro, "r")
run_code <- code_block(repro, "bash")

# ---- ReliefWeb ----------------------------------------------------------------

rw <- read_csv("data/processed/reliefweb_ukr_2022_2026_reports.csv", show_col_types = FALSE,
               col_types = cols(rw_id = col_character(), .default = col_guess()))
rw_summary <- read_csv("output/reliefweb_ukr_2022_2026_summary.csv", show_col_types = FALSE,
                       col_types = cols(year = col_character()))
rw_years <- count(rw, year) |> rename(reports = n)
rw22 <- filter(rw, year == 2022)
rw_formats <- count(rw22, format, sort = TRUE)
rw_months <- rw22 |> mutate(month = substr(date_original, 1, 7)) |> count(month)
cand_2022 <- rw_summary$health_mention[rw_summary$year == "2022"]
post_lag <- as.numeric(as.Date(rw22$date_created) - as.Date(rw22$date_original))
counted_on <- "28 Oct 2026"   # date of the ReliefWeb download (R/02_reliefweb_pull.R)

# ---- SHCC current file ----------------------------------------------------------

shcc <- read_excel(shcc_file) |>
  mutate(d = as.Date(Date), entered = as.Date(`Date Event Entered`),
         year = as.integer(format(d, "%Y")), lag = as.numeric(entered - d),
         oblast = `Admin 1`)
shcc_log <- paste(readLines(sub("\\.xlsx$", "_retrieved.txt", shcc_file)), collapse = "\n")
shcc_retrieved <- str_match(shcc_log, "retrieved: (\\d{4}-\\d{2}-\\d{2})")[, 2]
shcc_posted <- str_match(shcc_log, "hdx_last_modified: (\\d{4}-\\d{2}-\\d{2})")[, 2]

shcc_years <- count(shcc, year) |> filter(year >= 2016)
shcc_lag <- shcc |>
  filter(year >= 2022) |>
  group_by(year) |>
  summarise(median_lag = median(lag, na.rm = TRUE), .groups = "drop")
y22 <- filter(shcc, year == 2022)
y22_months <- tibble(month = sprintf("2022-%02d", 1:12)) |>
  left_join(count(y22, month = format(d, "%Y-%m")), by = "month") |>
  mutate(n = coalesce(n, 0L))
entry_months <- y22 |>
  count(month = as.Date(format(entered, "%Y-%m-01"))) |>
  arrange(desc(n)) |>
  slice_head(n = 4)
entry_months_txt <- paste0(entry_months$n, " entered in ", format(entry_months$month, "%B %Y"))
entry_months_txt <- paste0(paste(entry_months_txt[-4], collapse = ", "), " and ", entry_months_txt[4])
no_info <- y22$oblast == "No Information"

# ---- SHCC releases (R/08_shcc_versions.R) -------------------------------------

versions <- read_csv(file.path(pilot, "shcc_versions.csv"), show_col_types = FALSE) |>
  rename(incidents_2022 = incidents)
timing <- read_csv(file.path(pilot, "shcc_entry_timing.csv"), show_col_types = FALSE)
first_rel <- read_csv(file.path(pilot, "shcc_first_release.csv"), show_col_types = FALSE)
inc22 <- read_csv("data/processed/shcc_ukr_2022_incidents.csv", show_col_types = FALSE)

v <- function(k, col) versions[[col]][versions$key == k]
rel_label <- c(dd_2023 = "Feb 2023", ukr_2022 = "May 2023", ukr_2022_2024 = "May 2025",
               ukr_2022_2025 = "May 2026",
               current = format(as.Date(shcc_posted), "%b %Y"))   # month the current file was updated
# The May 2023 Ukraine file and the May 2023 global file hold the same incidents; one is shown
releases <- versions |>
  filter(key %in% names(rel_label)) |>
  mutate(label = unname(rel_label[key]), value = incidents_2022, still = ids_in_current)
stopifnot(v("ukr_2022", "incidents_2022") == v("shcc_2022_global", "incidents_2022"))
first_rel <- first_rel |>
  mutate(label = c(dd_2023 = "First release, Feb 2023", shcc_2022_global = "May 2023",
                   ukr_2022_2024 = "May 2025", ukr_2022_2025 = "May 2026",
                   current = "Only in the current file")[first_release])
n_cur <- v("current", "incidents_2022")
t_at <- function(lbl) timing$entered_by[timing$label == lbl]

# What was known when: weekly, 24 Feb 2022 to 28 Feb 2023
days <- seq(invasion, as.Date("2023-02-28"), by = "week")
days <- unique(c(days, as.Date("2023-02-28")))
inc_post <- filter(inc22, date >= invasion)
quotes <- read_csv("data/processed/reliefweb_quoted_totals.csv", show_col_types = FALSE,
                   col_types = cols(rw_id = col_character())) |>
  mutate(date_original = as.Date(date_original))
who <- quotes |>
  filter(organisation == "WHO") |>
  group_by(rw_id, date_original, source, url) |>
  summarise(count = max(count), .groups = "drop") |>
  arrange(date_original)
known <- tibble(day = days) |>
  rowwise() |>
  mutate(occurred = sum(inc_post$date <= day),
         entered = sum(inc_post$entered <= day, na.rm = TRUE),
         who_max = suppressWarnings(max(who$count[who$date_original <= day]))) |>
  ungroup() |>
  mutate(who_max = if_else(is.finite(who_max), who_max, NA_real_))
who_by_dec <- max(who$count[who$date_original <= as.Date("2022-12-31")])
who_dec_date <- min(who$date_original[who$count == who_by_dec])
end22 <- filter(known, day == max(day[day <= as.Date("2022-12-31")]))
entered_end22 <- sum(inc_post$entered <= as.Date("2022-12-31"), na.rm = TRUE)
occurred_end22 <- nrow(inc_post)

# ---- Map: incidents of the model-run year by oblast ---------------------------------

ym <- filter(shcc, year == m_year) |>
  mutate(
    l_all = 1L,
    l_facility = as.integer(`Number of Attacks on Health Facilities Reporting Destruction` > 0 |
                              `Number of Attacks on Health Facilities Reporting Damaged` > 0),
    l_children = as.integer(`Attacks On Children's Hospitals` != "NotApplicable"),
    l_transport = as.integer(suppressWarnings(as.numeric(`Health Transportation Destroyed`)) > 0 |
                               `Health Transportation Damaged` > 0 |
                               `Health Transportation Stolen/Hijacked` > 0 |
                               `Attacks on Emergency Medical Services` != "NotApplicable"),
    l_hw = `Health Workers Killed` + `Health Workers Injured`
  )
layer_defs <- tibble(
  key = c("all", "facility", "children", "transport", "hw"),
  label = c("All attacks on health care", "Health facilities damaged or destroyed",
            "Attacks on children's hospitals", "Ambulances and emergency medical services",
            "Health workers killed or injured"),
  unit = c("incidents", "incidents", "incidents", "incidents", "health workers")
)
# SHCC place names to map units. Kyiv city districts go to Kyiv city; the
# boundary file has Crimea and Sevastopol separately, SHCC one Crimean Peninsula.
shcc_unit <- function(a) {
  case_when(a %in% c("Zaporizhia Oblast", "Zaporizhzhia Oblast") ~ "Zaporizhia Oblast",
            a == "Odesa Oblast" ~ "Odessa Oblast",
            str_detect(a, regex("district$", ignore_case = TRUE)) ~ "Kyiv",
            a %in% c("Beryslav Raion", "Kherson Raion") ~ "Kherson Oblast",   # as in R/countries.R
            TRUE ~ a)
}
boundary_unit <- function(n) if_else(n %in% c("Autonomous Republic of Crimea", "Sevastopol"), "Crimean Peninsula", n)
display_name <- c("Zaporizhia Oblast" = "Zaporizhzhia Oblast", "Odessa Oblast" = "Odesa Oblast",
                  "Kyiv" = "Kyiv (city)", "Crimean Peninsula" = "Crimean Peninsula (Crimea and Sevastopol)")

no_info_m <- ym$oblast == "No Information"
by_unit <- ym |>
  filter(!no_info_m) |>
  mutate(unit = shcc_unit(oblast)) |>
  group_by(unit) |>
  summarise(across(starts_with("l_"), sum), .groups = "drop")

geo <- fromJSON(boundaries_file, simplifyVector = FALSE)
geo_units <- unique(boundary_unit(vapply(geo$features, \(f) f$properties$shapeName, "")))
unmatched <- setdiff(by_unit$unit, geo_units)
if (length(unmatched) > 0) stop("SHCC places with no map unit: ", paste(unmatched, collapse = ", "))

units <- tibble(unit = geo_units) |>
  left_join(by_unit, by = "unit") |>
  mutate(across(starts_with("l_"), \(x) coalesce(x, 0)),
         name = coalesce(unname(display_name[unit]), unit)) |>
  rename_with(\(x) str_remove(x, "^l_"), starts_with("l_"))

# Colour classes: lower bounds from the non-zero values (quintiles)
make_bins <- function(v) {
  nz <- sort(v[v > 0])
  if (length(nz) == 0) return(integer(0))
  b <- unique(as.integer(quantile(nz, c(0, 0.2, 0.4, 0.6, 0.8), type = 1)))
  b[1] <- 1L
  unique(b)
}
layers <- layer_defs |>
  rowwise() |>
  mutate(bins = list(make_bins(units[[key]])),
         mapped = sum(units[[key]]),
         total = sum(ym[[paste0("l_", key)]]),
         no_oblast = total - mapped) |>
  ungroup()

# Outlines: equirectangular projection around Ukraine's centre, scaled to 800
# units wide; points closer than 0.6 units to the last kept point are dropped.
rings_of <- function(g) if (g$type == "Polygon") g$coordinates else unlist(g$coordinates, recursive = FALSE)
ring_xy <- function(r) cbind(vapply(r, \(p) p[[1]], 0), vapply(r, \(p) p[[2]], 0))
all_xy <- do.call(rbind, lapply(geo$features, \(f) do.call(rbind, lapply(rings_of(f$geometry), ring_xy))))
lon0 <- mean(range(all_xy[, 1]))
lat0 <- mean(range(all_xy[, 2]))
kx <- cos(lat0 * pi / 180)
proj <- function(m) cbind((m[, 1] - lon0) * kx, -(m[, 2] - lat0))
p_all <- proj(all_xy)
map_w <- 800
scale_k <- map_w / diff(range(p_all[, 1]))
map_h <- ceiling(diff(range(p_all[, 2])) * scale_k)
to_px <- function(m) cbind((m[, 1] - min(p_all[, 1])) * scale_k, (m[, 2] - min(p_all[, 2])) * scale_k)
thin <- function(m, tol = 0.6) {
  keep <- 1L
  last <- m[1, ]
  for (i in seq_len(nrow(m))[-1]) {
    if (sum((m[i, ] - last)^2) >= tol^2) {
      keep <- c(keep, i)
      last <- m[i, ]
    }
  }
  m[unique(c(keep, nrow(m))), , drop = FALSE]
}
ring_path <- function(r) {
  m <- thin(to_px(proj(ring_xy(r))))
  if (nrow(m) < 4) return("")
  paste0("M", paste(sprintf("%.1f,%.1f", m[, 1], m[, 2]), collapse = "L"), "Z")
}
features <- lapply(geo$features, function(f) {
  list(unit = boundary_unit(f$properties$shapeName),
       d = paste(vapply(rings_of(f$geometry), ring_path, ""), collapse = ""))
})
boundaries_retrieved <- str_match(
  paste(readLines(sub("\\.geojson$", "_retrieved.txt", boundaries_file)), collapse = "\n"),
  "retrieved: (\\d{4}-\\d{2}-\\d{2})")[, 2]

# ---- Screening test (20 reports coded by hand) --------------------------------------------------------

metrics <- read_csv(file.path(hand_dir, "output/metrics_20.csv"), show_col_types = FALSE)
m_model <- filter(metrics, method == "model")
m_kw <- filter(metrics, method == "keyword rule")

runs <- list.files(file.path(hand_dir, "data/processed/llm_runs"),
                   pattern = "^sample20_\\d{8}_\\d{6}\\.csv$", full.names = TRUE)
run <- read_csv(max(runs), show_col_types = FALSE, col_types = cols(.default = col_character()))
hand <- read_excel(file.path(hand_dir, "data/processed/hand_codes_20.xlsx"), "Codes", col_types = "text")
sample20 <- read_csv(file.path(hand_dir, "data/processed/sample_20.csv"), show_col_types = FALSE,
                     col_types = cols(.default = col_character()))

log_txt <- paste(readLines(file.path(hand_dir, "output/sample_20_log.txt")), collapse = "\n")
log_num <- function(pattern) as.integer(str_match(log_txt, pattern)[, 2])
funnel <- tibble(
  label = c("Ukraine, dated 2022", "English", "English, 50 to 3,000 words",
            "...and mention health care (pool)", "Sample coded by hand"),
  value = c(log_num("dated 2022: (\\d+)"), log_num("English: (\\d+)"),
            log_num("words of page text: (\\d+)"), log_num("the pool\\): (\\d+)"), 20L)
)
pool_near <- log_num("near a harm word: +(\\d+)")
pool_only <- log_num("health term only: +(\\d+)")

disagree <- hand |>
  select(rw_id, hand = code_hand) |>
  inner_join(select(run, rw_id, model = code_llm, reason), by = "rw_id") |>
  filter(hand != model) |>
  left_join(select(sample20, id, rw_id, source, date_original, title), by = "rw_id") |>
  mutate(id = as.integer(id)) |>
  arrange(id)

run_cost <- sum(as.numeric(run$input_tokens)) / 1e6 * price_input +
  sum(as.numeric(run$output_tokens)) / 1e6 * price_output
per_1000 <- run_cost / nrow(run) * 1000

# ---- Model run on the reports of m_year (R/09) and the match to SHCC (R/11) --------

run_meta_file <- max(list.files("data/processed/llm_runs",
                                pattern = sprintf("^extract_ukr_%d_\\d{8}_\\d{6}_batch\\.json$", m_year),
                                full.names = TRUE))
run_meta <- fromJSON(run_meta_file)
m_reports_run <- read_csv(sub("_batch\\.json$", "_reports.csv", run_meta_file), show_col_types = FALSE,
                          col_types = cols(rw_id = "c"))
# Batch prices: half the list price; cached system prompt read at $0.20 and written at $5 per million
m_cost <- with(m_reports_run, (sum(input_tokens) * price_input + sum(cache_write_tokens) * 5 +
                                 sum(cache_read_tokens) * 0.20 + sum(output_tokens) * price_output) / 1e6 * 0.5)

# Day level only: attacks dated to the day, matched within days (R/11)
m_funnel <- read_csv(file.path(mpilot, "llm_funnel.csv"), show_col_types = FALSE) |>
  filter(is.na(level) | level == "day")
m_match <- read_csv(file.path(mpilot, "llm_match.csv"), show_col_types = FALSE) |>
  filter(level == "day") |>
  rename(window_days = window, shcc_with_oblast = shcc_with_area)
m_month <- read_csv(file.path(mpilot, "llm_by_month.csv"), show_col_types = FALSE)
m_oblast <- read_csv(file.path(mpilot, "llm_by_area.csv"), show_col_types = FALSE) |>
  rename(shcc_n = shcc)
# The two oblasts with the most SHCC incidents, to show why matches are set
# against coincidence: how often an incident falls there, and the probability of matching by coincidence
m_busy <- slice_max(m_oblast, shcc_n, n = 2, with_ties = FALSE)
m_period_days <- as.numeric(m_end - m_start) + 1
m_source <- read_csv(file.path(mpilot, "llm_by_source.csv"), show_col_types = FALSE)
# When each incident was first published can be measured only from releases kept as
# files, so that row is left out for years after the HDX file came to be updated in place
m_time <- read_csv(file.path(mpilot, "llm_timeliness.csv"), show_col_types = FALSE) |>
  filter(!str_starts(measure, "First ReliefWeb report to first HDX"))
# The checks against the hand codes and the WHO totals were run on the 2022 reports
m_hand <- read_csv(file.path(pilot, "llm_hand_code_check.csv"), show_col_types = FALSE, col_types = cols(rw_id = "c"))
m_tot <- read_csv(file.path(pilot, "llm_totals_check.csv"), show_col_types = FALSE, col_types = cols(rw_id = "c"))
m_events <- read_csv(sprintf("data/processed/llm_events_ukr_%d.csv", m_year), show_col_types = FALSE,
                     col_types = cols(first_rw_id = "c", sind_id = "c", possible_sind_id = "c")) |>
  filter(level == "day") |>
  mutate(shcc_status = str_replace(shcc_status, fixed("(no area)"), "(no oblast)"))

main_w <- 1
mm <- filter(m_match, window_days == main_w)
fn <- function(step) m_funnel$n[m_funnel$step == step]
m_status <- function(s) sum(m_events$shcc_status == s)
tm <- function(prefix, col = "median_days") m_time[[col]][str_starts(m_time$measure, fixed(prefix))]
src_ii <- filter(m_source, str_detect(group, "only by Insecurity Insight"))
src_other <- filter(m_source, !str_detect(group, "only by Insecurity Insight"))

window_label <- c("0" = "The same day", "1" = "±1 day", "3" = "±3 days", "7" = "±7 days")
m_match_rows <- paste0(
  "<tr><th>", window_label[as.character(m_match$window_days)], "</th><td class=\"num\">",
  fmt_n(m_match$events_matched), " of ", fmt_n(m_match$events), "</td><td class=\"num\">",
  pct(m_match$share_events_matched), "</td><td class=\"num\">", pct(m_match$chance_share_events_matched),
  "</td><td class=\"num\">", fmt_n(m_match$shcc_matched), "</td><td class=\"num\">",
  sprintf("%.1f%%", 100 * m_match$share_shcc_matched), "</td><td class=\"num\">",
  sprintf("%.1f%%", 100 * m_match$chance_share_shcc_matched), "</td></tr>", collapse = "\n")

time_label <- c("Attack to first ReliefWeb report (model events)" = "Attack to the first ReliefWeb report (attacks the model found)",
                "Attack to SHCC entry (SHCC YEAR incidents)" = "Attack to entry in the SHCC database (all SHCC incidents dated YEAR)",
                "Attack to SHCC entry (matched events)" = "Attack to SHCC entry (matched attacks)",
                "First ReliefWeb report to SHCC entry (matched events)" = "First ReliefWeb report to SHCC entry (matched attacks)",
                "First ReliefWeb report to first HDX release (matched events)" = "First ReliefWeb report to the first HDX release with the incident (matched attacks)")
fmt_day <- function(x) vapply(x, \(v) if (v == round(v)) fmt_n(round(v)) else sprintf("%.1f", v), "")
names(time_label) <- str_replace(names(time_label), "YEAR", as.character(m_year))
time_label <- str_replace(time_label, "YEAR", as.character(m_year))
m_time_rows <- paste0("<tr><th>", time_label[m_time$measure], "</th><td class=\"num\">", fmt_n(m_time$n),
                      "</td><td class=\"num\">", fmt_day(m_time$median_days), "</td><td class=\"num\">",
                      fmt_day(m_time$p25_days), "–", fmt_day(m_time$p75_days), "</td></tr>", collapse = "\n")

# The oblasts with the most attacks in the record and among the attacks the model found
and_list <- function(x) if (length(x) < 3) paste(x, collapse = " and ") else
  paste0(paste(head(x, -1), collapse = ", "), " and ", tail(x, 1))
top3_shcc <- slice_max(m_oblast, shcc_n, n = 3, with_ties = FALSE)$area
top3_model <- slice_max(m_oblast, events, n = 3, with_ties = FALSE)$area
m_busy_text <- if (setequal(top3_shcc, top3_model)) {
  sprintf("The published record and the model point to the same front-line oblasts: %s hold the most attacks in both.", and_list(top3_shcc))
} else {
  sprintf("The published record holds the most attacks in %s; the model found the most in %s.", and_list(top3_shcc), and_list(top3_model))
}
# The attack reported most often, to show why repeats are removed
m_top <- slice_max(m_events, n_reports, n = 1, with_ties = FALSE)
m_top_text <- with(m_top, if (!is.na(facility)) sprintf("the attack on the %s in %s on %s", facility, coalesce(settlement, area), fmt_date(date))
                   else sprintf("an attack in %s on %s", coalesce(settlement, area), fmt_date(date)))

# Insecurity Insight posts its own updates on ReliefWeb, so some matches can be circular
m_circular_text <- if (nrow(src_ii) == 0) {
  sprintf("Insecurity Insight posts its own updates on ReliefWeb, but none of the %s attacks reached ReliefWeb only through them, so none of the matches is circular in that way.",
          fmt_n(nrow(m_events)))
} else {
  sprintf("Part of the match is circular. Insecurity Insight posts its own updates on ReliefWeb, and %s of the attacks reached ReliefWeb only through them (%s matched). Of the %s attacks also reported by other organisations, %s (%s) match, against a %s probability of matching by coincidence.",
          fmt_n(src_ii$events), if (src_ii$matched == src_ii$events) "all" else fmt_n(src_ii$matched),
          fmt_n(src_other$events), fmt_n(src_other$matched), pct(src_other$share_matched), pct(src_other$chance_share))
}

# The 2022 run, for the publication delay: the summary figure, the trade-offs and the key message
t22 <- read_csv(file.path(pilot, "llm_timeliness.csv"), show_col_types = FALSE)
# Attacks whose reports state a given detail (llm_response.csv: one row per detail)
resp_n <- function(dir, what) {
  r <- read_csv(file.path(dir, "llm_response.csv"), show_col_types = FALSE)
  r$events_with[r$measure == what]
}
tm22 <- function(prefix, col = "median_days") t22[[col]][str_starts(t22$measure, fixed(prefix))]
mm22 <- read_csv(file.path(pilot, "llm_match.csv"), show_col_types = FALSE) |> filter(level == "day", window == main_w)

hand_yes_n <- sum(m_hand$code_hand == "yes")
hand_agree <- sum(m_hand$code_hand == m_hand$code_now)
same_as_first <- sum(m_hand$code_first_run == m_hand$code_now)
m_hand_text <- sprintf(
  "The model's codes for the %d reports coded by hand agree with the hand codes on %d. It codes yes %d of the %d coded yes by hand, as in the hand-coding test, and gives the same code as the first run on these 20 reports for %d of the %d reports.",
  nrow(m_hand), hand_agree, sum(m_hand$code_hand == "yes" & m_hand$code_now == "yes"), hand_yes_n,
  same_as_first, nrow(m_hand))
tot_n <- function(a) sum(m_tot$agreement == a)
m_tot_text <- sprintf(
  "In the reports both methods read, the text pattern found a WHO total of attacks on health care in %d reports. The model recorded a WHO total in %d of them, with the same number in %d. It also recorded a WHO total in %d reports the pattern missed.",
  tot_n("same count") + tot_n("different count") + tot_n("pattern only"),
  tot_n("same count") + tot_n("different count"), tot_n("same count"), tot_n("model only"))

# ---- Fill the template ------------------------------------------------------------

dis_rows <- paste0("<tr><td>", disagree$id, "</td><td>", esc(disagree$source), ", ",
                   fmt_date(disagree$date_original), '</td><td><a href="https://reliefweb.int/node/',
                   disagree$rw_id, '">', esc(str_squish(disagree$title)),
                   "</a></td><td>", disagree$hand, "</td><td>", disagree$model, "</td></tr>",
                   collapse = "\n")
f2 <-function(x) sprintf("%.2f", x)
layer_n <- function(k, col) fmt_n(layers[[col]][layers$key == k])

# ---- The record in each pilot (R/08), and Syria (R/11) --------------------------------

source("R/countries.R")
syr_year <- 2025
pilot_label <- c("ukr 2022" = "Ukraine 2022", "ukr 2025" = "Ukraine 2025", "syr 2023" = "Syria 2023",
                 "syr 2025" = "Syria 2025", "pse 2023" = "oPt 2023")
record3 <- bind_rows(lapply(names(pilot_label), function(p) {
  cty <- pick_country(strsplit(p, " ")[[1]])
  iso3 <- cty$iso3
  d <- pilot_dir(cty)
  ver <- read_csv(file.path(d, "shcc_versions.csv"), show_col_types = FALSE)
  tim <- read_csv(file.path(d, "shcc_entry_timing.csv"), show_col_types = FALSE)
  inc <- read_csv(sprintf("data/processed/shcc_%s_%d_incidents.csv", iso3, cty$year), show_col_types = FALSE)
  first_key <- cty$first_release_order[1]
  no_release <- first_key == "current"   # no earlier release of this year was kept
  tibble(
    Pilot = pilot_label[[p]],
    `First release` = if (no_release) "none kept" else str_remove(ver$version[ver$key == first_key], "^v\\. "),
    `Incidents then` = if (no_release) "" else fmt_n(ver$incidents[ver$key == first_key]),
    `Incidents now` = fmt_n(ver$incidents[ver$key == "current"]),
    `Entered by 31 Dec of the year` = pct(tim$share_of_current[tim$label == sprintf("31 Dec %d", cty$year)]),
    `Median days, attack to entry` = fmt_n(median(inc$lag_days, na.rm = TRUE))
  )
}))
src_pilots <- paste(sapply(c("ukr_2022", "ukr_2025", "syr_2023", "syr_2025", "pse_2023"), \(p) gh(sprintf("project/output/%s/", p), paste0(p, "/"))),
                    collapse = " · ")
src_pilots <- paste(src_pilots, "(<code>shcc_versions.csv</code>, <code>shcc_entry_timing.csv</code>) ·", gh("project/R/08_shcc_versions.R"))

syr_dir <- sprintf("output/syr_%d", syr_year)
syr_f <- read_csv(file.path(syr_dir, "llm_funnel.csv"), show_col_types = FALSE)
fs <- function(step, lv = "") syr_f$n[syr_f$step == step & coalesce(syr_f$level, "") == lv][1]
syr_m <- read_csv(file.path(syr_dir, "llm_match.csv"), show_col_types = FALSE)
syr_d <- filter(syr_m, level == "day", window == 1)
syr_mo <- filter(syr_m, level == "month", window == 0)
syr_ev <- read_csv(sprintf("data/processed/llm_events_syr_%d.csv", syr_year), show_col_types = FALSE,
                   col_types = cols(.default = "c"))
syr_text <- sprintf(paste(
  "The model read the %s English %d reports on Syria that mention health care and coded %s <code>yes</code>, listing %s incidents.",
  "Only %s are dated to the day: most come from monthly summaries. After removing repeats, %s attacks have a governorate,",
  "%s dated to the day and %s to the month only. By day, %s of the %s match an SHCC incident in the same governorate within a day",
  "(%s probability of matching by coincidence); by month, joining attacks in the same place and month, %s of the %s match (%s, against %s). They cover %s of the %s SHCC incidents of %d",
  "that give a governorate."),
  fmt_n(fs("Reports sent to the model")), syr_year, fs("Reports coded yes (a specific attack)"),
  fs("Incidents the model listed", "day"), fs("Dated to the day", "day"), nrow(syr_ev),
  sum(syr_ev$level == "day"), sum(syr_ev$level == "month"), syr_d$events_matched, syr_d$events,
  pct(syr_d$chance_share_events_matched), syr_mo$events_matched, syr_mo$events, pct(syr_mo$share_events_matched),
  pct(syr_mo$chance_share_events_matched), pct(syr_mo$share_shcc_matched), syr_mo$shcc_with_area, syr_year)
src_syr <- paste(gh(sprintf("project/%s/llm_funnel.csv", syr_dir)), "·", gh(sprintf("project/%s/llm_match.csv", syr_dir)), "·",
                 gh(sprintf("project/data/processed/llm_events_syr_%d.csv", syr_year)), "·", gh("project/R/11_match_shcc.R"))

# ---- Ukraine, 2022 and the model-run year side by side -------------------------------

# One model run: the reports read, the attacks found, the match to SHCC, the delays and the cost
run_facts <- function(iso3, year) {
  d <- sprintf("output/%s_%d", iso3, year)
  f <- read_csv(file.path(d, "llm_funnel.csv"), show_col_types = FALSE)
  fs <- function(step) f$n[f$step == step][1]
  mt <- read_csv(file.path(d, "llm_match.csv"), show_col_types = FALSE) |> filter(level == "day", window == main_w)
  ti <- read_csv(file.path(d, "llm_timeliness.csv"), show_col_types = FALSE)
  tt <- function(prefix) ti$median_days[str_starts(ti$measure, fixed(prefix))]
  rr <- read_csv(sprintf("data/processed/llm_runs/extract_%s_%d_%s_reports.csv", iso3, year, f$run_id[1]),
                 show_col_types = FALSE, col_types = cols(rw_id = "c"))
  cost <- with(rr, (sum(input_tokens) * price_input + sum(cache_write_tokens) * 5 +
                      sum(cache_read_tokens) * 0.20 + sum(output_tokens) * price_output) / 1e6 * 0.5)
  list(reports = fs("Reports sent to the model"), yes = fs("Reports coded yes (a specific attack)"),
       events = mt$events, match = mt$share_events_matched, chance = mt$chance_share_events_matched,
       cover = mt$shcc_matched / mt$shcc_with_area,
       to_report = tt("Attack to first ReliefWeb"), report_to_entry = tt("First ReliefWeb report to SHCC entry"),
       report_to_pub = tt("First ReliefWeb report to first HDX"), per_1000 = cost / nrow(rr) * 1000)
}
r22 <- run_facts("ukr", 2022)
rm_ <- run_facts("ukr", m_year)
rec <- function(label, col) record3[[col]][record3$Pilot == label]
rec22 <- function(col) rec("Ukraine 2022", col)
recm <- function(col) rec(sprintf("Ukraine %d", m_year), col)
both <- function(f) c(f(r22), f(rm_))
change_rows <- tribble(
  ~group, ~measure, ~y22, ~ym,
  "The SHCC record", "Incidents of the year in the current file", rec22("Incidents now"), recm("Incidents now"),
  "The SHCC record", "Incidents of the year in the first release kept",
    sprintf("%s (v. %s)", rec22("Incidents then"), rec22("First release")), sprintf("%s (v. %s)", recm("Incidents then"), recm("First release")),
  "The SHCC record", "Entered by 31 December of the year", rec22("Entered by 31 Dec of the year"), recm("Entered by 31 Dec of the year"),
  "The SHCC record", "Median days from attack to entry", rec22("Median days, attack to entry"), recm("Median days, attack to entry"),
  "The model on ReliefWeb", "English reports that mention health care", fmt_n(r22$reports), fmt_n(rm_$reports),
  "The model on ReliefWeb", "Reports coded as describing a specific attack", fmt_n(r22$yes), fmt_n(rm_$yes),
  "The model on ReliefWeb", "Attacks dated to the day, with an oblast, after removing repeats", fmt_n(r22$events), fmt_n(rm_$events),
  "The model on ReliefWeb", sprintf("Matched to an SHCC incident within ±%d day (probability of matching by coincidence)", main_w),
    sprintf("%s (%s)", pct(r22$match), pct(r22$chance)), sprintf("%s (%s)", pct(rm_$match), pct(rm_$chance)),
  "The model on ReliefWeb", "SHCC incidents with an oblast that the model's attacks cover", pct(r22$cover), pct(rm_$cover),
  "The model on ReliefWeb", "Median days from attack to the first ReliefWeb report", fmt_day(r22$to_report), fmt_day(rm_$to_report),
  "The model on ReliefWeb", "Median days from the first report to SHCC entry (matched attacks)", fmt_day(r22$report_to_entry), fmt_day(rm_$report_to_entry),
  "The model on ReliefWeb", "Median days from the first report to the first HDX release (matched attacks)", fmt_day(r22$report_to_pub), "cannot be measured*",
  "The model on ReliefWeb", "Model cost per 1,000 reports (batch prices)", sprintf("$%.2f", r22$per_1000), sprintf("$%.2f", rm_$per_1000)
)
change_table <- paste0(
  '<div class="scroll"><table class="change"><thead><tr><th></th><th class="num">Ukraine 2022</th><th class="num">Ukraine ', m_year,
  '</th></tr></thead><tbody>',
  paste0(sapply(unique(change_rows$group), function(g) {
    x <- filter(change_rows, group == g)
    paste0('<tr class="grp"><th colspan="3">', esc(g), '</th></tr>',
           paste0('<tr><th scope="row">', esc(x$measure), '</th><td class="num">', esc(x$y22), '</td><td class="num">', esc(x$ym), '</td></tr>',
                  collapse = ""))
  }), collapse = ""),
  '</tbody></table></div>')
syr23 <- function(col) rec("Syria 2023", col)
syrm <- function(col) rec(sprintf("Syria %d", syr_year), col)
change_syr <- sprintf(
  "In Syria, %s of the %d incidents were entered by 31 December, against %s for 2023; the median from attack to entry was %s days, against %s.",
  syrm("Entered by 31 Dec of the year"), syr_year, syr23("Entered by 31 Dec of the year"),
  syrm("Median days, attack to entry"), syr23("Median days, attack to entry"))
src_change <- paste(gh("project/output/ukr_2022/"), "·", gh(sprintf("project/%s/", mpilot)), "·",
                    gh("project/R/08_shcc_versions.R"), "·", gh("project/R/11_match_shcc.R"))

values <- list(
  site_url = site_url, repo_url = repo_url,
  built_on = fmt_date(Sys.Date()),
  question = md_inline(question), audience = md_inline(audience),
  problem_html = problem_html, why_html = why_html,
  install_code = install_code, run_code = run_code,
  f_countries = gh("project/R/countries.R"), f_live_job = gh(".github/workflows/live-map.yml"), f_live_pull = gh("project/R/18_live_pull.R"),
  f_live_code = gh("project/R/19_live_code.R"), f_live_build = gh("project/R/20_live_build.R"),
  f_live_sources = gh("project/data/live_sources.csv"), f_live_json = gh("docs/data/live/incidents.json"),
  f_versions = gh("project/output/ukr_2022/shcc_versions.csv"),
  f_first = gh("project/output/ukr_2022/shcc_first_release.csv"),
  f_timing = gh("project/output/ukr_2022/shcc_entry_timing.csv"),
  f_quoted = gh("project/data/processed/reliefweb_quoted_totals.csv"),
  f_reports = gh("project/data/processed/reliefweb_ukr_2022_2026_reports.csv"),
  f_codebook = gh("project/docs/codebook_screen_v1.md"),
  f_extract = gh("project/docs/codebook_extract_v2.md"),
  alternatives_table = html_table(alternatives),
  alt_cards = alt_cards, crit_cards = crit_cards,
  criteria_table = html_table(drop_result_refs(criteria)),
  outcomes_intro = md_inline(paste(outcomes_intro, collapse = " ")),
  outcomes_table = html_table(drop_result_refs(outcomes)),
  pilots_table = html_table(record3), src_pilots = src_pilots, syr_text = syr_text, src_syr = src_syr,
  not_yet = md_inline(str_remove(not_yet, "^\\*\\*Limits\\.\\*\\* ")),
  counted_on = counted_on,
  rw_total = fmt_n(nrow(rw)),
  rw_2022 = fmt_n(nrow(rw22)),
  cand_2022 = fmt_n(cand_2022),
  rw_top_format = esc(rw_formats$format[1]),
  rw_top_format_n = fmt_n(rw_formats$n[1]),
  rw_peak_month = format(as.Date(paste0(rw_months$month[which.max(rw_months$n)], "-01")), "%B"),
  rw_peak_month_n = fmt_n(max(rw_months$n)),
  post_lag_median = fmt_n(median(post_lag, na.rm = TRUE)),
  post_lag_1day = pct(mean(post_lag <= 1, na.rm = TRUE)),
  shcc_n = fmt_n(nrow(shcc)),
  shcc_min = fmt_date(min(shcc$d)), shcc_max = fmt_date(max(shcc$d)),
  shcc_retrieved = fmt_date(shcc_retrieved), shcc_posted = fmt_date(shcc_posted),
  shcc_posted_month = format(as.Date(shcc_posted), "%b %Y"),   # month the current file was updated on HDX
  shcc_2022 = fmt_n(nrow(y22)),
  shcc_2022_2026 = fmt_n(sum(shcc$year >= 2022)),
  lag_2022 = fmt_n(shcc_lag$median_lag[shcc_lag$year == 2022]),
  entry_months = entry_months_txt,
  shcc_peak_month = format(as.Date(paste0(y22_months$month[which.max(y22_months$n)], "-01")), "%B"),
  shcc_peak_month_n = fmt_n(max(y22_months$n)),
  m_year = m_year, syr_year = syr_year, shcc_m = fmt_n(nrow(ym)),
  m_period = sprintf("%s to %s", trimws(format(m_start, "%e %b")), fmt_date(m_end)),
  lag_m = fmt_n(shcc_lag$median_lag[shcc_lag$year == m_year]),
  no_oblast_n = fmt_n(sum(no_info_m)), no_oblast_pct = pct(mean(no_info_m)),
  facility_m = layer_n("facility", "total"), children_m = layer_n("children", "total"),
  transport_m = layer_n("transport", "total"), hw_m = layer_n("hw", "total"),
  boundaries_retrieved = fmt_date(boundaries_retrieved),
  rel_first = fmt_n(v("dd_2023", "incidents_2022")),
  rel_first_still = fmt_n(v("dd_2023", "ids_in_current")),
  rel_first_gone = fmt_n(v("dd_2023", "ids_not_in_current")),
  rel_may23 = fmt_n(v("ukr_2022", "incidents_2022")),
  rel_may23_still = fmt_n(v("ukr_2022", "ids_in_current")),
  rel_may23_share = pct(v("ukr_2022", "ids_in_current") / n_cur),
  rel_may25 = fmt_n(v("ukr_2022_2024", "incidents_2022")),
  rel_may26 = fmt_n(v("ukr_2022_2025", "incidents_2022")),
  rel_cur = fmt_n(n_cur),
  rel_growth = pct(n_cur / v("dd_2023", "incidents_2022") - 1),
  first_in_first = fmt_n(first_rel$n[first_rel$first_release == "dd_2023"]),
  first_in_first_pct = pct(first_rel$n[first_rel$first_release == "dd_2023"] / n_cur),
  first_in_may25 = fmt_n(first_rel$n[first_rel$first_release == "ukr_2022_2024"]),
  entered_2022 = fmt_n(t_at("31 Dec 2022")),
  entered_2022_pct = pct(t_at("31 Dec 2022") / n_cur),
  entered_after_pct = pct(1 - t_at("31 Dec 2022") / n_cur),
  entered_may23 = fmt_n(t_at("SHCC annual data, May 2023")),
  entered_may23_pct = pct(t_at("SHCC annual data, May 2023") / n_cur),
  entered_2023 = fmt_n(t_at("31 Dec 2023")),
  entered_2023_pct = pct(t_at("31 Dec 2023") / n_cur),
  who_reports = fmt_n(n_distinct(quotes$rw_id)),
  who_n = fmt_n(nrow(who)),
  who_dec = fmt_n(who_by_dec), who_dec_date = fmt_date(who_dec_date),
  occurred_end22 = fmt_n(occurred_end22), entered_end22 = fmt_n(entered_end22),
  pool_near = fmt_n(pool_near), pool_only = fmt_n(pool_only), pool_n = fmt_n(funnel$value[4]),
  hand_yes = sum(hand$code_hand == "yes"), hand_no = sum(hand$code_hand == "no"),
  acc_model = f2(m_model$accuracy), baseline = f2(m_model$baseline),
  prec_model = f2(m_model$precision), rec_model = f2(m_model$recall),
  tp = m_model$tp, fp = m_model$fp, fn = m_model$fn, tn = m_model$tn,
  kw_tp = m_kw$tp, kw_fp = m_kw$fp, kw_fn = m_kw$fn, kw_tn = m_kw$tn,
  n_dis = nrow(disagree),
  n_dis_hand_yes = sum(disagree$hand == "yes" & disagree$model == "no"),
  n_dis_b2 = sum(str_detect(disagree$reason, "B2")),
  run_cost = sprintf("$%.2f", run_cost), per_1000 = sprintf("$%.2f", per_1000),
  dis_rows = dis_rows,
  m_model = run_meta$model,
  # created_at is in UTC; the date is given in New York time, as on the toolkit page
  m_run_date = fmt_date(as.Date(as.POSIXct(substr(run_meta$created_at, 1, 19), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC"),
                                tz = "America/New_York")),
  m_cost = sprintf("$%.2f", m_cost), m_per_1000 = sprintf("$%.2f", m_cost / nrow(m_reports_run) * 1000),
  m_reports = fmt_n(fn("Reports sent to the model")),
  m_coded = fmt_n(fn("Reports coded (a valid answer)")),
  m_yes = fmt_n(fn("Reports coded yes (a specific attack)")),
  m_yes_pct = pct(fn("Reports coded yes (a specific attack)") / fn("Reports coded (a valid answer)")),
  m_incidents = fmt_n(fn("Incidents the model listed")),
  m_events = fmt_n(nrow(m_events)),
  m_window = main_w,
  m_matched = fmt_n(mm$events_matched),
  m_match_pct = pct(mm$share_events_matched),
  m_chance_pct = pct(mm$chance_share_events_matched),
  m_beyond = fmt_n(round(mm$matched_beyond_chance)),
  m_same_day_pct = pct(m_match$share_events_matched[m_match$window_days == 0]),
  m_same_day_chance = pct(m_match$chance_share_events_matched[m_match$window_days == 0]),
  m_shcc_known = fmt_n(mm$shcc_with_oblast),
  m_period_days = fmt_n(m_period_days),
  m_busy = paste(fmt_n(m_busy$shcc_n), "incidents in", m_busy$area, collapse = " and "),
  m_busy_every = paste(floor(m_period_days / max(m_busy$shcc_n)), "to", ceiling(m_period_days / min(m_busy$shcc_n))),
  m_busy_text = m_busy_text,
  change_table = change_table, change_syr = change_syr, src_change = src_change,
  m_rw_reports = fmt_n(rm_$reports), m22_rw_reports = fmt_n(r22$reports),
  m_rel_first = recm("Incidents then"), m_rel_first_v = recm("First release"), m_rel_cur = recm("Incidents now"),
  m_busy_areas = paste(m_busy$area, collapse = " and "),
  m_busy_chance = paste(pct(m_busy$chance_share), collapse = " and "),
  m_shcc_cov = sprintf("%.0f%%", 100 * mm$share_shcc_matched),
  m_repeat = fmt_n(m_status("likely repeat of a matched attack")),
  m_possible = fmt_n(m_status("possibly in SHCC (no oblast)")),
  m_notfound = fmt_n(m_status("not found in SHCC")),
  m_ii_only = if (nrow(src_ii) == 0) "none" else fmt_n(src_ii$events),
  m_circular_text = m_circular_text,
  m_other_n = fmt_n(src_other$events), m_other_matched = fmt_n(src_other$matched),
  m_other_pct = pct(src_other$share_matched), m_other_chance = pct(src_other$chance_share),
  m_top_text = esc(m_top_text), m_top_reports = fmt_n(m_top$n_reports),

  m_notfound_text = sprintf("%s %s no SHCC incident nearby", fmt_n(m_status("not found in SHCC")),
                            if (m_status("not found in SHCC") == 1) "has" else "have"),
  m_days_report = fmt_day(tm("Attack to first ReliefWeb")),
  m_within7 = pct(tm("Attack to first ReliefWeb", "share_reported_within_7_days")),
  m_shcc_lag = fmt_day(tm(sprintf("Attack to SHCC entry (SHCC %d", m_year))),
  m_matched_entry = fmt_day(tm("Attack to SHCC entry (matched")),
  m_report_to_entry = fmt_day(tm("First ReliefWeb report to SHCC entry")),
  m22_events = fmt_n(mm22$events), m22_matched = fmt_n(mm22$events_matched),
  m22_match_pct = pct(mm22$share_events_matched), m22_chance_pct = pct(mm22$chance_share_events_matched),
  m22_days_report = fmt_day(tm22("Attack to first ReliefWeb")),
  m22_report_to_entry = fmt_day(tm22("First ReliefWeb report to SHCC entry")),
  m22_report_to_pub = fmt_day(tm22("First ReliefWeb report to first HDX")),
  src_m22_time = paste(gh("project/output/ukr_2022/llm_timeliness.csv"), "·", gh("project/R/11_match_shcc.R")),
  # What the reports say about intent, which the public SHCC file does not hold (R/11, llm_response.csv)
  m_resp_n = fmt_n(resp_n(mpilot, "events")), m_sign_n = fmt_n(resp_n(mpilot, "any_intent_sign")),
  m_intent_n = fmt_n(resp_n(mpilot, "intent_reported")),
  m22_resp_n = fmt_n(resp_n(pilot, "events")), m22_sign_n = fmt_n(resp_n(pilot, "any_intent_sign")),
  src_resp = paste(gh(sprintf("project/%s/llm_response.csv", mpilot)), "·", gh("project/output/ukr_2022/llm_response.csv")),
  m_match_rows = m_match_rows, m_time_rows = m_time_rows,
  m_hand_text = m_hand_text, m_tot_text = m_tot_text,
  src_m_funnel = paste(gh(sprintf("project/%s/llm_funnel.csv", mpilot)), "·", gh("project/R/09_code_reports_llm.R"), "·",
                       gh("project/R/11_match_shcc.R")),
  src_m_months = paste(gh(sprintf("project/%s/llm_by_month.csv", mpilot)), "·", gh("project/R/11_match_shcc.R")),
  src_m_match = paste(gh(sprintf("project/%s/llm_match.csv", mpilot)), "·", gh(sprintf("project/%s/llm_by_area.csv", mpilot)), "·",
                      gh(sprintf("project/%s/llm_by_source.csv", mpilot)), "·", gh("project/R/11_match_shcc.R")),
  src_m_time = paste(gh(sprintf("project/%s/llm_timeliness.csv", mpilot)), "·", gh("project/R/11_match_shcc.R")),
  src_m_events = paste(gh(sprintf("project/data/processed/llm_events_ukr_%d.csv", m_year)), "·",
                       gh("project/data/processed/llm_runs/", "llm_runs/"), "(the model's answers, the prompt and the schema)"),
  src_m_checks = paste(gh("project/output/ukr_2022/llm_hand_code_check.csv"), "·",
                       gh("project/output/ukr_2022/llm_totals_check.csv")),
  # Links to the files behind each figure
  src_rw = paste(gh("project/data/processed/reliefweb_ukr_2022_2026_reports.csv"), "·", gh("project/R/05_reliefweb_combine.R")),
  src_shcc = paste(gh("project/R/03_download_shcc.R"), "(downloads the HDX file)"),
  src_versions = paste(gh("project/output/ukr_2022/shcc_versions.csv"), "·", gh("project/R/08_shcc_versions.R")),
  src_first = paste(gh("project/output/ukr_2022/shcc_first_release.csv"), "·", gh("project/R/08_shcc_versions.R")),
  src_known = paste(gh("project/data/processed/reliefweb_quoted_totals.csv"), "·", gh("project/R/10_quoted_totals.R"), "·",
                    gh("project/R/08_shcc_versions.R")),
  src_map = paste(gh("project/R/12_build_site.R"), "·", gh("project/R/06_download_ukraine_boundaries.R")),
  src_hand = paste(gh("hand-coding/output/metrics_20.csv"), "·", gh("hand-coding/R/04_evaluate.R")),
  src_funnel = paste(gh("hand-coding/output/sample_20_log.txt"), "·", gh("hand-coding/R/01_sample_20.R")),
  src_codes = paste(gh("hand-coding/data/processed/hand_codes_20.xlsx"), "·",
                    gh("hand-coding/data/processed/llm_runs/", "llm_runs/"), "·", gh("hand-coding/R/04_evaluate.R")),
  src_readme = gh("README.md"), src_site = gh("project/R/12_build_site.R"),
  src_template = gh("project/R/templates/site.html")
)

chart_data <- list(
  rw_years = transmute(rw_years, label = as.character(year), value = reports),
  rw_formats = transmute(rw_formats, label = format, value = n),
  rw_months = transmute(rw_months, label = format(as.Date(paste0(month, "-01")), "%b"), value = n),
  shcc_years = transmute(shcc_years, label = as.character(year), value = n),
  shcc_months = transmute(y22_months, label = format(as.Date(paste0(month, "-01")), "%b"), value = n),
  shcc_lag = transmute(shcc_lag, label = as.character(year), value = median_lag),
  releases = select(releases, label, value, still, version),
  first_release = select(first_rel, label, value = n),
  known = transmute(known, day = as.character(day), occurred, entered, who_max),
  who_points = transmute(who, day = as.character(date_original), value = count, source,
                         url = paste0("https://reliefweb.int/node/", rw_id)),
  release_point = list(day = "2023-02-21", value = v("dd_2023", "incidents_2022")),
  funnel = funnel,
  metrics = tibble(label = c("Accuracy", "Precision (yes)", "Recall (yes)", "F1 (yes)"),
                   model = c(m_model$accuracy, m_model$precision, m_model$recall, m_model$f1),
                   keyword = c(m_kw$accuracy, m_kw$precision, m_kw$recall, m_kw$f1)),
  m_funnel = transmute(m_funnel, label = step, value = n),
  m_year = m_year,
  m_months = transmute(filter(m_month, month >= format(m_start, "%Y-%m"), month <= format(m_end, "%Y-%m")),
                       label = format(as.Date(paste0(month, "-01")), "%b"), model = model_events, shcc = shcc_incidents),
  m_chance = transmute(m_match, label = unname(window_label[as.character(window_days)]),
                       observed = share_events_matched, chance = chance_share_events_matched),
  m_oblast = filter(m_oblast, events > 0 | shcc_n > 0),
  m_events = transmute(m_events, date = as.character(date), area, settlement, facility, summary, n_reports,
                       first_report = as.character(first_report), source = first_source, url = first_url,
                       status = shcc_status, sind_id),
  map = list(width = map_w, height = map_h, features = features,
             units = arrange(units, desc(all)),
             layers = select(layers, key, label, unit, bins, mapped, total, no_oblast))
)
json <- toJSON(chart_data, dataframe = "rows", auto_unbox = TRUE, digits = 4, na = "null") |>
  str_replace_all(fixed("</"), "<\\/")

html <- paste(readLines(template_file, warn = FALSE), collapse = "\n")
for (k in names(values)) html <- str_replace_all(html, fixed(paste0("{{", k, "}}")), as.character(values[[k]]))
html <- str_replace(html, fixed("{{chart_json}}"), json)

left <- str_extract_all(html, "\\{\\{[a-z0-9_]+\\}\\}")[[1]]
if (length(left) > 0) stop("Unfilled placeholders: ", paste(unique(left), collapse = ", "))

dir.create(dirname(out_file), showWarnings = FALSE)
writeLines(html, out_file)
message("Saved ", normalizePath(out_file), " (", round(file.size(out_file) / 1024), " KB)")
message(sprintf("Releases: %s. Entered by 31 Dec 2022: %s of %s. WHO count quoted by December 2022: %s.",
                paste(releases$value, collapse = ", "), t_at("31 Dec 2022"), n_cur, who_by_dec))
