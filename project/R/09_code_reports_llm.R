# 09_code_reports_llm.R
#
# Stages 2 and 3 of the Analysis Plan: a language model screens each ReliefWeb
# report for attacks on health care and fills in an incident card for every
# attack it describes, plus any totals it quotes (for example "WHO has
# verified 136 attacks on health care").
#
# Reports coded: one country and year, English, at least 50 words of page text,
# and mentioning health care at least once (flags from R/05_reliefweb_combine.R).
# The model reads what the hand coder read: title, type, source, date and the
# full page text. Attachments (PDFs) are not read.
#
# Codebooks, sent unchanged as the system prompt, the same for every country:
#   docs/codebook_screen_v1.md    stage 2, frozen 28 Oct 2026
#   docs/codebook_extract_v2.md   stage 3, one codebook for all countries, 3 Dec 2026
#
# Model settings follow hand-coding/R/03_code_llm.R: claude-opus-5-5, effort
# medium, API version 2026-10-21, structured output (JSON schema below), no
# fallback model, so every code comes from one model. Requests go through the
# Message Batches API, which costs half the standard price. Temperature cannot
# be set on this API version, so a second run can give different codes.
#
# Needs (not in the repository):
#   data/raw/reliefweb/<iso3>_2022_2026_reports.rds   report text (R/02, R/05; ReliefWeb app name)
#   ANTHROPIC_API_KEY in ~/.Renviron
#
# Usage, from the project/ folder (country and year default to ukr 2022):
#   Rscript R/09_code_reports_llm.R syr 2023 --estimate          size and cost only; sends nothing
#   Rscript R/09_code_reports_llm.R syr 2023 --test [rw_id ...]  three reports (or the ids given),
#                                                                printed only
#   Rscript R/09_code_reports_llm.R syr 2023 --submit            creates the batch
#   Rscript R/09_code_reports_llm.R syr 2023 --collect [--wait]  fetches results of the newest batch
#                                                                for that country and year
#
# Writes, for each run (run id = date and time of --submit):
#   data/processed/llm_runs/extract_<iso3>_<year>_<run>_batch.json      batch id and settings
#   data/processed/llm_runs/extract_<iso3>_<year>_<run>_prompt.txt      exact system prompt
#   data/processed/llm_runs/extract_<iso3>_<year>_<run>_schema.json     exact output schema
#   data/processed/llm_runs/extract_<iso3>_<year>_<run>_reports.csv     one row per report: code, reason, tokens
#   data/processed/llm_runs/extract_<iso3>_<year>_<run>_incidents.csv   one row per incident card
#   data/processed/llm_runs/extract_<iso3>_<year>_<run>_totals.csv      one row per quoted total
#   data/raw/llm_batches/<batch id>_results.jsonl                      raw API results (not pushed)

suppressPackageStartupMessages(library(dplyr))
library(readr)
library(httr2)
suppressPackageStartupMessages(library(jsonlite))

# ---- Settings ---------------------------------------------------------------

args <- commandArgs(trailingOnly = TRUE)
iso3 <- c(grep("^[a-z]{3}$", args, value = TRUE), "ukr")[1]
year <- as.integer(c(grep("^20[0-9]{2}$", args, value = TRUE), "2022")[1])
mode <- intersect(c("--estimate", "--test", "--submit", "--collect"), args)
if (length(mode) != 1) stop("Give one of --estimate, --test, --submit, --collect.")

country_names <- c(ukr = "Ukraine", syr = "Syria", pse = "occupied Palestinian territory",
                   sdn = "Sudan", mmr = "Myanmar", yem = "Yemen", afg = "Afghanistan",
                   cod = "Democratic Republic of the Congo", hti = "Haiti", lbn = "Lebanon")
country <- if (iso3 %in% names(country_names)) country_names[[iso3]] else toupper(iso3)

model <- "claude-opus-5-5"
effort <- "medium"
api_version <- "2026-10-21"
max_tokens <- 16000
reports_file <- sprintf("data/raw/reliefweb/%s_2022_2026_reports.rds", iso3)
codebooks <- c("docs/codebook_screen_v1.md", "docs/codebook_extract_v2.md")
run_dir <- "data/processed/llm_runs"
raw_dir <- "data/raw/llm_batches"
api <- "https://api.anthropic.com/v1/messages/batches"
run_prefix <- sprintf("extract_%s_%d_", iso3, year)

# US dollars per million tokens, Anthropic list prices for claude-opus-5-5
# (Claude API reference cached 2026-11-03). Batches cost half. Cache writes are
# 1.25 times the input price; cache reads $0.20.
price <- list(input = 4.00, output = 20.00, cache_write = 5.00, cache_read = 0.20, batch = 0.5)

# ---- Reports ----------------------------------------------------------------

docs <- readRDS(reports_file) |>
  filter(.data$year == .env$year, english, words_50, health_mention) |>
  select(rw_id, title, format, source, date_original, body) |>
  mutate(rw_id = as.character(rw_id), title = gsub("\\s+", " ", title)) |>
  arrange(date_original, rw_id)

doc_text <- function(d) {
  paste0("Title: ", d$title, "\n",
         "Type: ", d$format, "\n",
         "Source: ", d$source, "\n",
         "Date: ", d$date_original, "\n",
         "Country (ReliefWeb primary country): ", country, "\n\n",
         "Page text:\n", coalesce(d$body, ""))
}

# ---- Prompt and schema ------------------------------------------------------

codebook_text <- vapply(codebooks, \(f) paste(readLines(f, warn = FALSE), collapse = "\n"), "")

system_prompt <- paste0(
  "You code incident reports for a research project on attacks on health care in armed conflict. ",
  "Apply the two codebooks below to the report the user sends. Use only the text given.\n\n",
  "1. Screening. Answer `attack_hc` (`yes` or `no`) with the screening codebook. ",
  "Give a one-sentence reason that points to the sentence in the report, or the codebook rule, that decided it.\n",
  "2. Incidents. If `attack_hc` is `yes`, fill in one incident card for every incident in the report, following Parts A and B of the extraction codebook. ",
  "If it is `no`, return an empty list.\n",
  "3. Totals. List every total the report gives, following Part C of the extraction codebook, whatever the screening answer.\n\n",
  "The date in the report header is the report's own date; use it to work out relative dates such as \"yesterday\".",
  "\n\n<screening_codebook>\n", codebook_text[1], "\n</screening_codebook>",
  "\n\n<extraction_codebook>\n", codebook_text[2], "\n</extraction_codebook>"
)

enum <- function(v) list(type = "string", enum = as.list(v))
nullable <- function(s) list(anyOf = list(s, list(type = "null")))
obj <- function(props) list(type = "object", properties = props,
                            required = as.list(names(props)), additionalProperties = FALSE)
yes_no <- enum(c("yes", "no"))
count_or_null <- nullable(list(type = "integer"))
# The API allows at most 16 fields that can be null, so text fields that can be
# empty ("or empty" in the codebook) are strings, with "" for empty
text_or_empty <- list(type = "string")

# Field names and values as in docs/codebook_extract_v2.md, Part B
incident <- obj(list(
  incident_date = nullable(list(type = "string", format = "date")),
  incident_month = text_or_empty,
  date_basis = enum(c("stated", "worked_out", "month_only", "unknown")),
  country = list(type = "string"),
  admin1 = text_or_empty,
  settlement = text_or_empty,
  facility_name = text_or_empty,
  targets = list(type = "array", items = enum(c("health_facility", "health_transport", "health_worker",
                                                "patient", "medical_supplies"))),
  facility_type = enum(c("hospital", "primary_care", "mobile_clinic", "pharmacy", "laboratory",
                         "medical_warehouse", "medical_school", "other", "none")),
  location = enum(c("in_facility", "near_facility", "road_or_checkpoint", "other_place", "not_stated")),
  facility_harm = enum(c("destroyed", "damaged", "none_or_unclear")),
  armed_entry = yes_no,
  military_occupation = yes_no,
  supplies_looted = yes_no,
  transport_harm = enum(c("destroyed", "damaged", "stolen_or_hijacked", "none_or_unclear")),
  transport_n = count_or_null,
  emergency_services = yes_no,
  children_or_maternity = yes_no,
  utilities_hit = yes_no,
  hw_killed = count_or_null, hw_injured = count_or_null,
  hw_kidnapped = count_or_null, hw_arrested = count_or_null,
  patients_killed = count_or_null, patients_injured = count_or_null,
  others_killed = count_or_null, others_injured = count_or_null,
  any_death = enum(c("yes", "no", "not_stated")),
  weapon = enum(c("air_strike", "drone", "missile", "rocket", "shelling_or_artillery", "cluster_munition",
                  "mine_or_ied", "unspecified_explosive", "firearms", "arson_or_other",
                  "no_direct_violence", "not_stated")),
  perpetrator_type = enum(c("state_military", "state_police_or_security", "state_authorities",
                            "non_state_armed_group", "unidentified_armed_men", "multiple", "not_stated",
                            "non_conflict_actor")),
  perpetrator_name = text_or_empty,
  intent_as_reported = enum(c("deliberate", "unintentional", "disputed", "not_stated")),
  intent_signs = list(type = "array", items = enum(c("direct_hit", "repeat_strike", "double_tap",
                                                     "marked_or_notified", "precision_weapon",
                                                     "military_use_claimed", "warning_given"))),
  service_impact = enum(c("closed", "partly_suspended", "evacuated_or_patients_moved", "continued", "not_stated")),
  days_out_of_service = count_or_null,
  certainty = enum(c("reported", "alleged")),
  summary = list(type = "string")
))
total <- obj(list(
  country = list(type = "string"),
  organisation = enum(c("WHO", "OHCHR", "ministry_of_health", "Insecurity_Insight_or_SHCC",
                        "Physicians_for_Human_Rights", "other", "not_stated")),
  measure = enum(c("attacks_on_health_care", "health_facilities_damaged_or_destroyed",
                   "health_workers_killed", "health_workers_injured", "other")),
  count = list(type = "integer"),
  period_start = nullable(list(type = "string", format = "date")),
  as_of = nullable(list(type = "string", format = "date"))
))
schema <- obj(list(
  attack_hc = enum(c("yes", "no")),
  reason = list(type = "string"),
  incidents = list(type = "array", items = incident),
  totals = list(type = "array", items = total)
))

request_params <- function(d) list(
  model = model,
  max_tokens = max_tokens,
  system = list(list(type = "text", text = system_prompt, cache_control = list(type = "ephemeral"))),
  output_config = list(effort = effort, format = list(type = "json_schema", schema = schema)),
  messages = list(list(role = "user", content = doc_text(d)))
)

anthropic <- function(url) {
  key <- Sys.getenv("ANTHROPIC_API_KEY")
  if (key == "") stop("ANTHROPIC_API_KEY is not set in ~/.Renviron.")
  request(url) |>
    req_headers(`x-api-key` = key, `anthropic-version` = api_version, .redact = "x-api-key") |>
    req_retry(max_tries = 4, is_transient = \(r) resp_status(r) %in% c(429, 500, 502, 503, 529)) |>
    req_error(body = \(r) tryCatch(resp_body_json(r)$error$message, error = \(e) NULL))
}

# ---- --estimate -------------------------------------------------------------

if (mode == "--estimate") {
  chars <- nchar(system_prompt) * nrow(docs) + sum(vapply(seq_len(nrow(docs)), \(i) nchar(doc_text(docs[i, ])), 0))
  est_in <- chars / 4            # about 4 characters per token
  est_out <- nrow(docs) * 600    # guess: short thinking plus the JSON answer
  cost <- (est_in / 1e6 * price$input + est_out / 1e6 * price$output) * price$batch
  message(sprintf("%d reports. About %s input tokens (%s of them the system prompt) and %s output tokens.",
                  nrow(docs), format(round(est_in), big.mark = ","),
                  format(round(nchar(system_prompt) / 4 * nrow(docs)), big.mark = ","),
                  format(est_out, big.mark = ",")))
  message(sprintf("Batch cost without prompt caching: about $%.2f. Caching the system prompt lowers it.", cost))
  quit(save = "no")
}

# ---- --test: three reports through the standard endpoint, printed only ------

if (mode == "--test") {
  ids <- args[grepl("^\\d+$", args)]
  test <- if (length(ids) > 0) filter(docs, rw_id %in% ids) else slice_sample(docs, n = 3)
  for (i in seq_len(nrow(test))) {
    resp <- anthropic("https://api.anthropic.com/v1/messages") |>
      req_body_json(request_params(test[i, ]), auto_unbox = TRUE) |>
      req_perform() |>
      resp_body_json()
    text <- Filter(\(blk) blk$type == "text", resp$content)
    message("\n== ReliefWeb ", test$rw_id[i], ": ", test$title[i])
    message("stop: ", resp$stop_reason, "; tokens in ", resp$usage$input_tokens, " (cache write ",
            resp$usage$cache_creation_input_tokens, ", read ", resp$usage$cache_read_input_tokens,
            "), out ", resp$usage$output_tokens)
    if (length(text) > 0) cat(prettify(text[[1]]$text), "\n")
  }
  quit(save = "no")
}

# ---- --submit ---------------------------------------------------------------

if (mode == "--submit") {
  run_id <- format(Sys.time(), "%Y%m%d_%H%M%S")
  reqs <- lapply(seq_len(nrow(docs)), \(i) list(custom_id = paste0("rw_", docs$rw_id[i]),
                                                params = request_params(docs[i, ])))
  batch <- anthropic(api) |>
    req_body_json(list(requests = reqs), auto_unbox = TRUE) |>
    req_perform() |>
    resp_body_json()

  dir.create(run_dir, recursive = TRUE, showWarnings = FALSE)
  stem <- file.path(run_dir, paste0(run_prefix, run_id))
  writeLines(system_prompt, paste0(stem, "_prompt.txt"))
  write(toJSON(schema, auto_unbox = TRUE, pretty = TRUE), paste0(stem, "_schema.json"))
  write(toJSON(list(run_id = run_id, batch_id = batch$id, created_at = batch$created_at,
                    n_requests = nrow(docs), model = model, effort = effort, api_version = api_version,
                    max_tokens = max_tokens,
                    codebooks = as.list(codebooks), codebook_md5 = as.list(unname(tools::md5sum(codebooks))),
                    country = iso3, year = year,
                    reports = sprintf("%s, dated %d, English, 50+ words of page text, mentions health care", country, year)),
             auto_unbox = TRUE, pretty = TRUE), paste0(stem, "_batch.json"))
  message("Submitted batch ", batch$id, " with ", nrow(docs), " requests. Run id ", run_id, ".")
  quit(save = "no")
}

# ---- --collect --------------------------------------------------------------

batch_files <- list.files(run_dir, pattern = paste0("^", run_prefix, "\\d{8}_\\d{6}_batch\\.json$"), full.names = TRUE)
if (length(batch_files) == 0) stop("No submitted batch found in ", run_dir, ".")
meta <- fromJSON(max(batch_files))
stem <- sub("_batch\\.json$", "", max(batch_files))

repeat {
  b <- anthropic(file.path(api, meta$batch_id)) |> req_perform() |> resp_body_json()
  message(format(Sys.time(), "%H:%M"), "  ", b$processing_status, ": ",
          paste(names(b$request_counts), unlist(b$request_counts), sep = " ", collapse = ", "))
  if (b$processing_status == "ended" || !("--wait" %in% args)) break
  Sys.sleep(60)
}
if (b$processing_status != "ended") quit(save = "no")

dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)
raw_file <- file.path(raw_dir, paste0(meta$batch_id, "_results.jsonl"))
invisible(anthropic(b$results_url) |> req_perform(path = raw_file))

lines <- readLines(raw_file, warn = FALSE)
parsed <- lapply(lines, \(l) fromJSON(l, simplifyVector = FALSE))

`%||%` <- function(a, b) if (is.null(a)) b else a
num <- function(x) if (is.null(x)) NA else x

rows <- lapply(parsed, function(r) {
  rw_id <- sub("^rw_", "", r$custom_id)
  base <- tibble(rw_id = rw_id, result = r$result$type)
  if (r$result$type != "succeeded") return(list(report = base, incidents = NULL, totals = NULL))
  m <- r$result$message
  text <- Filter(\(blk) blk$type == "text", m$content)
  ans <- if (m$stop_reason == "end_turn" && length(text) > 0) {
    tryCatch(fromJSON(text[[1]]$text, simplifyVector = FALSE), error = \(e) NULL)
  } else NULL
  report <- base |> mutate(
    attack_hc = ans$attack_hc %||% NA_character_,
    reason = ans$reason %||% NA_character_,
    n_incidents = length(ans$incidents %||% list()),
    n_totals = length(ans$totals %||% list()),
    stop_reason = m$stop_reason,
    model_used = m$model,
    input_tokens = num(m$usage$input_tokens),
    cache_write_tokens = num(m$usage$cache_creation_input_tokens),
    cache_read_tokens = num(m$usage$cache_read_input_tokens),
    output_tokens = num(m$usage$output_tokens)
  )
  inc <- lapply(seq_along(ans$incidents), function(k) {
    x <- ans$incidents[[k]]
    one <- function(v) if (is.null(v)) NA else v
    flat <- lapply(x, \(v) if (is.list(v)) paste(unlist(v), collapse = "; ") else one(v))
    as_tibble(c(list(rw_id = rw_id, incident_k = k), flat))
  })
  tot <- lapply(seq_along(ans$totals), function(k) {
    x <- ans$totals[[k]]
    tibble(rw_id = rw_id, total_k = k, country = x$country, organisation = x$organisation, measure = x$measure,
           count = x$count, period_start = x$period_start %||% NA_character_, as_of = x$as_of %||% NA_character_)
  })
  list(report = report, incidents = bind_rows(inc), totals = bind_rows(tot))
})

reports <- bind_rows(lapply(rows, `[[`, "report")) |>
  mutate(run_id = meta$run_id, batch_id = meta$batch_id, model_requested = meta$model, effort = meta$effort)
incidents <- bind_rows(lapply(rows, `[[`, "incidents"))
totals <- bind_rows(lapply(rows, `[[`, "totals"))

write_csv(reports, paste0(stem, "_reports.csv"), na = "")
write_csv(incidents, paste0(stem, "_incidents.csv"), na = "")
write_csv(totals, paste0(stem, "_totals.csv"), na = "")

# ---- Report -----------------------------------------------------------------

print(count(reports, result, stop_reason, attack_hc))
cost <- with(reports, (sum(input_tokens, na.rm = TRUE) * price$input +
                         sum(cache_write_tokens, na.rm = TRUE) * price$cache_write +
                         sum(cache_read_tokens, na.rm = TRUE) * price$cache_read +
                         sum(output_tokens, na.rm = TRUE) * price$output) / 1e6 * price$batch)
message(sprintf("%d reports coded yes, %d incidents, %d totals. Cost about $%.2f (batch prices).",
                sum(reports$attack_hc == "yes", na.rm = TRUE), nrow(incidents), nrow(totals), cost))
message("Model that answered: ", paste(unique(na.omit(reports$model_used)), collapse = ", "))
message("Saved ", stem, "_reports.csv, _incidents.csv, _totals.csv")
