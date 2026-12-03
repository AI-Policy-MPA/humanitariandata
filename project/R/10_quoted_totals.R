# 10_quoted_totals.R
#
# Totals of attacks on health care in Ukraine that ReliefWeb reports quoted at
# the time, for example "WHO has verified 43 attacks on health care since 24
# February". These show what OCHA's own information service carried while the
# coded record (R/08_shcc_versions.R) was still being entered.
#
# Method: a fixed text pattern, not a language model. Each sentence of the
# title and page text of English reports dated 24 Feb 2022 to 28 Feb 2023 is
# searched for a number followed by "attacks on health care" (or healthcare,
# health facilities, medical facilities). The sentence is assigned to an
# organisation by name (WHO and its Surveillance System for Attacks on Health
# Care; Insecurity Insight and its partners; Ukraine's Ministry of Health), or
# "not stated". Sentences about other countries or global totals are dropped.
# One row per report, organisation and measure: the largest count quoted.
#
# Input (not in the repository): data/raw/reliefweb/ukr_2022_2026_reports.rds
#   (R/02_reliefweb_pull.R and R/05_reliefweb_combine.R; needs a ReliefWeb app name)
#
# Writes:
#   data/processed/reliefweb_quoted_totals.csv   counts, organisation, report ids and dates (no text)
#   data/raw/reliefweb/quoted_totals_sentences.csv  the matched sentences, for checking (not pushed)
#
# Run from the project/ folder:
#   Rscript R/10_quoted_totals.R

suppressPackageStartupMessages(library(dplyr))
library(readr)
library(stringr)
library(tidyr)

reports <- readRDS("data/raw/reliefweb/ukr_2022_2026_reports.rds") |>
  filter(english, date_original >= "2022-02-24", date_original <= "2023-02-28") |>
  mutate(rw_id = as.character(rw_id))

number <- "(\\d{1,3}(?:,\\d{3})+|\\d+)"
qualifier <- "(more than|over|at least|nearly|almost|some|around|about)?\\s*"
# "attacks on health care workers" is a subtype, not a total, so a following "worker" or "personnel" is excluded
measure_pat <- "(attacks?\\s+(?:on|against)\\s+(?:health(?:\\s*-\\s*|\\s+)?care|healthcare|health\\s+facilities|health-care\\s+facilities|medical\\s+facilities|hospitals))(?!\\s+(?:workers?|personnel|staff))"
pattern <- regex(paste0(qualifier, number, "\\s+(?:verified\\s+|confirmed\\s+|documented\\s+|reported\\s+|recorded\\s+)?", measure_pat),
                 ignore_case = TRUE)

sentences <- reports |>
  transmute(rw_id, date_original, date_created, source, url, text = paste(title, coalesce(body, ""), sep = ". ")) |>
  mutate(sentence = str_split(text, "(?<=[.!?])\\s+|\\n+")) |>
  select(-text) |>
  unnest(sentence) |>
  filter(str_detect(sentence, pattern))

# Organisation named in the sentence; if none, the report's own source when it
# is one of these organisations (for example a WHO situation report)
ii_pat <- "Insecurity Insight|Physicians for Human Rights|\\bPHR\\b|attacksonhealthukraine|eyeWitness|Ukrainian Healthcare Cent|Safeguarding Health in Conflict"
org_of <- function(s, source) {
  case_when(
    str_detect(s, regex("\\bWHO\\b|World Health Organi[sz]ation|Surveillance System for Attacks", ignore_case = FALSE)) ~ "WHO",
    str_detect(s, regex(ii_pat, ignore_case = TRUE)) ~ "Insecurity Insight and partners",
    str_detect(s, regex("Ministry of Health|\\bMoH\\b", ignore_case = TRUE)) ~ "Ministry of Health of Ukraine",
    str_detect(source, regex("^WHO$|^WHO;|; WHO$", ignore_case = FALSE)) ~ "WHO",
    str_detect(source, regex("Insecurity Insight|PHR", ignore_case = FALSE)) ~ "Insecurity Insight and partners",
    TRUE ~ "not stated"
  )
}
# Totals for other places or the whole world, not Ukraine
elsewhere <- regex("globally|worldwide|around the world|across the world|in \\d+ countries|health care in conflict\\b|Syria|Yemen|Afghanistan|Ethiopia|Gaza|Sudan|Myanmar", ignore_case = TRUE)

hits <- sentences |>
  filter(!str_detect(sentence, elsewhere)) |>
  mutate(m = str_match_all(sentence, pattern)) |>
  mutate(m = lapply(m, as.data.frame)) |>
  unnest(m) |>
  transmute(rw_id, date_original, date_created, source, url, sentence = str_squish(sentence),
            qualifier = str_to_lower(coalesce(V2, "")), count = as.integer(str_remove_all(V3, ",")),
            measure = if_else(str_detect(V4, regex("facilit|hospital", ignore_case = TRUE)),
                              "attacks on health facilities", "attacks on health care"),
            organisation = org_of(sentence, source)) |>
  # Drop numbers that are dates or tiny counts of a single event ("2 attacks on hospitals in Kharkiv")
  filter(count >= 10, count < 5000)

totals <- hits |>
  group_by(rw_id, date_original, date_created, source, url, organisation, measure) |>
  slice_max(count, n = 1, with_ties = FALSE) |>
  ungroup() |>
  select(rw_id, date_original, date_created, source, organisation, measure, qualifier, count, url) |>
  arrange(date_original, rw_id)

write_csv(totals, "data/processed/reliefweb_quoted_totals.csv")
write_csv(hits, "data/raw/reliefweb/quoted_totals_sentences.csv")

message(nrow(totals), " totals in ", n_distinct(totals$rw_id), " reports.")
print(count(totals, organisation, measure))
print(totals |> filter(organisation == "WHO", measure == "attacks on health care") |>
        group_by(month = substr(date_original, 1, 7)) |> summarise(max_count = max(count), reports = n()), n = 20)
