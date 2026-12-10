# 16_code_posts_llm.R
#
# Social media pilot, step 2: the model reads the 50 sampled Telegram posts
# (R/15_telegram_pull.R) twice.
#
#  1. Cards. The same system prompt (both frozen codebooks) and the same output
#     schema as the Ukraine 2022 ReliefWeb run, read from that run's saved files,
#     so each post gets exactly the incident card a ReliefWeb report would.
#  2. Source. A short second request asks where the post says its information
#     comes from and where the event took place. It does not ask the model whether
#     a post was written by AI: text alone is not reliable evidence of that, and
#     the metadata checks are made in R/17_social_pilot.R.
#
# The model sees what a reader of the channel sees: the channel, the date, whether
# the post was forwarded and from where, and the post text. It does not see photos
# or videos. Same model and settings as R/09 (claude-opus-5-5, effort medium for the
# cards, low for the source question), through the Message Batches API.
#
# Needs (not in the repository):
#   data/raw/telegram/sample_text.csv            post text (R/15)
#   ANTHROPIC_API_KEY in ~/.Renviron
#
# Usage, from the project/ folder:
#   Rscript R/16_code_posts_llm.R --estimate          size and cost only; sends nothing
#   Rscript R/16_code_posts_llm.R --submit            creates the batch
#   Rscript R/16_code_posts_llm.R --collect [--wait]  fetches the results
#
# Writes
#   data/processed/llm_runs/posts_ukr_2022_<run>_batch.json       batch id and settings
#   data/processed/llm_runs/posts_ukr_2022_<run>_reports.csv      one row per post: code, reason, tokens
#   data/processed/llm_runs/posts_ukr_2022_<run>_incidents.csv    one row per incident card
#   data/processed/llm_runs/posts_ukr_2022_<run>_totals.csv       one row per quoted total
#   data/processed/llm_runs/posts_ukr_2022_<run>_source.csv       one row per post: stated source, place
#   data/raw/llm_batches/<batch id>_results.jsonl                 raw API results (not pushed)

suppressPackageStartupMessages(library(dplyr))
library(readr)
library(httr2)
suppressPackageStartupMessages(library(jsonlite))

args <- commandArgs(trailingOnly = TRUE)
mode <- intersect(c("--estimate", "--submit", "--collect"), args)
if (length(mode) != 1) stop("Give one of --estimate, --submit, --collect.")

model <- "claude-opus-5-5"
api_version <- "2026-10-21"
max_tokens <- 16000
run_dir <- "data/processed/llm_runs"
raw_dir <- "data/raw/llm_batches"
api <- "https://api.anthropic.com/v1/messages/batches"
run_prefix <- "posts_ukr_2022_"
price <- list(input = 4.00, output = 20.00, cache_write = 5.00, cache_read = 0.20, batch = 0.5)

# The ReliefWeb run whose prompt and schema are reused, word for word
pilot_stem <- sub("_batch\\.json$", "", max(list.files(run_dir, pattern = "^extract_ukr_2022_\\d{8}_\\d{6}_batch\\.json$",
                                                         full.names = TRUE)))
system_prompt <- paste(readLines(paste0(pilot_stem, "_prompt.txt"), warn = FALSE), collapse = "\n")
schema <- fromJSON(paste0(pilot_stem, "_schema.json"), simplifyVector = FALSE)

# ---- Posts ----------------------------------------------------------------------

meta <- read_csv("data/processed/telegram_ukr_2022_sample.csv", show_col_types = FALSE)
posts <- read_csv("data/raw/telegram/sample_text.csv", show_col_types = FALSE) |>
  select(post, text) |>
  inner_join(meta, by = "post") |>
  mutate(id = gsub("[^A-Za-z0-9_]", "_", post))
if (nrow(posts) != nrow(meta)) stop("Post text and sample metadata do not match; rerun R/15.")

post_text <- function(p) {
  paste0("Title: none (Telegram post)\n",
         "Type: Telegram post\n",
         "Source: ", p$organisation, " (public Telegram channel @", p$handle, ")\n",
         if (!is.na(p$forwarded_from)) paste0("Forwarded from: ", p$forwarded_from, "\n") else "",
         "Date: ", p$date, "\n",
         "Country (the channel's country): Ukraine\n\n",
         "Post text:\n", coalesce(p$text, ""))
}

# ---- Second question: where the information comes from -----------------------------

source_prompt <- paste(
  "You read a post from a public Telegram channel about the war in Ukraine.",
  "Answer only from the post as given; do not guess.",
  "`source_stated`: who the post says the information comes from, in a few words of English, or an empty string if it does not say.",
  "`source_kind`: the kind of source the post names; `the_channel_itself` when the channel reports in its own name without citing anyone else.",
  "`event_place`: the town, district or region where the events described took place, in English, or an empty string.",
  "`event_in_ukraine`: whether the events described took place in Ukraine.",
  "`language`: the main language of the post as an ISO 639-1 code."
)
enum <- function(v) list(type = "string", enum = as.list(v))
source_schema <- list(
  type = "object", additionalProperties = FALSE,
  required = list("source_stated", "source_kind", "event_place", "event_in_ukraine", "language"),
  properties = list(
    source_stated = list(type = "string"),
    source_kind = enum(c("the_channel_itself", "regional_or_local_authority", "national_authority",
                         "health_or_emergency_service", "armed_forces", "prosecutor_or_police", "aid_organisation",
                         "media", "eyewitness_or_resident", "another_channel", "not_stated")),
    event_place = list(type = "string"),
    event_in_ukraine = enum(c("yes", "no", "unclear")),
    language = list(type = "string")
  )
)

card_params <- function(p) list(
  model = model, max_tokens = max_tokens,
  system = list(list(type = "text", text = system_prompt, cache_control = list(type = "ephemeral"))),
  output_config = list(effort = "medium", format = list(type = "json_schema", schema = schema)),
  messages = list(list(role = "user", content = post_text(p)))
)
source_params <- function(p) list(
  model = model, max_tokens = 4000,
  system = source_prompt,
  output_config = list(effort = "low", format = list(type = "json_schema", schema = source_schema)),
  messages = list(list(role = "user", content = post_text(p)))
)

anthropic <- function(url) {
  key <- Sys.getenv("ANTHROPIC_API_KEY")
  if (key == "") stop("ANTHROPIC_API_KEY is not set in ~/.Renviron.")
  request(url) |>
    req_headers(`x-api-key` = key, `anthropic-version` = api_version, .redact = "x-api-key") |>
    req_retry(max_tries = 4, is_transient = \(r) resp_status(r) %in% c(429, 500, 502, 503, 529)) |>
    req_error(body = \(r) tryCatch(resp_body_json(r)$error$message, error = \(e) NULL))
}

# ---- --estimate -----------------------------------------------------------------------

if (mode == "--estimate") {
  chars_posts <- sum(vapply(seq_len(nrow(posts)), \(i) nchar(post_text(posts[i, ])), 0))
  sys_tok <- nchar(system_prompt) / 4
  # Cards: system prompt written to the cache once, read 49 times; about 900 output tokens each.
  # Source: short prompt, about 300 output tokens each.
  cards <- (sys_tok * price$cache_write + sys_tok * (nrow(posts) - 1) * price$cache_read +
              chars_posts / 4 * price$input + nrow(posts) * 900 * price$output) / 1e6
  cards_nocache <- (sys_tok * nrow(posts) * price$input + chars_posts / 4 * price$input +
                      nrow(posts) * 900 * price$output) / 1e6
  src <- ((nchar(source_prompt) + chars_posts / nrow(posts)) / 4 * nrow(posts) * price$input +
            nrow(posts) * 300 * price$output) / 1e6
  message(sprintf("%d posts, median %.0f words. Batch cost about $%.2f with the codebook cached, $%.2f without.",
                  nrow(posts), median(posts$n_words), (cards + src) * price$batch, (cards_nocache + src) * price$batch))
  quit(save = "no")
}

# ---- --submit -----------------------------------------------------------------------------

if (mode == "--submit") {
  run_id <- format(Sys.time(), "%Y%m%d_%H%M%S")
  reqs <- c(lapply(seq_len(nrow(posts)), \(i) list(custom_id = paste0("card_", posts$id[i]), params = card_params(posts[i, ]))),
            lapply(seq_len(nrow(posts)), \(i) list(custom_id = paste0("src_", posts$id[i]), params = source_params(posts[i, ]))))
  batch <- anthropic(api) |> req_body_json(list(requests = reqs), auto_unbox = TRUE) |> req_perform() |> resp_body_json()
  stem <- file.path(run_dir, paste0(run_prefix, run_id))
  write(toJSON(list(run_id = run_id, batch_id = batch$id, created_at = batch$created_at, n_posts = nrow(posts),
                    model = model, effort_cards = "medium", effort_source = "low", api_version = api_version,
                    prompt_and_schema_from = basename(pilot_stem), source_prompt = source_prompt,
                    posts = "50 random 2022 posts mentioning hospitals, ambulances or medics (R/15)"),
             auto_unbox = TRUE, pretty = TRUE), paste0(stem, "_batch.json"))
  write(toJSON(source_schema, auto_unbox = TRUE, pretty = TRUE), paste0(stem, "_source_schema.json"))
  message("Submitted batch ", batch$id, " with ", length(reqs), " requests. Run id ", run_id, ".")
  quit(save = "no")
}

# ---- --collect ---------------------------------------------------------------------------

batch_file <- max(list.files(run_dir, pattern = paste0("^", run_prefix, "\\d{8}_\\d{6}_batch\\.json$"), full.names = TRUE))
meta_run <- fromJSON(batch_file)
stem <- sub("_batch\\.json$", "", batch_file)
repeat {
  b <- anthropic(file.path(api, meta_run$batch_id)) |> req_perform() |> resp_body_json()
  message(format(Sys.time(), "%H:%M"), "  ", b$processing_status, ": ",
          paste(names(b$request_counts), unlist(b$request_counts), sep = " ", collapse = ", "))
  if (b$processing_status == "ended" || !("--wait" %in% args)) break
  Sys.sleep(60)
}
if (b$processing_status != "ended") quit(save = "no")

dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)
raw_file <- file.path(raw_dir, paste0(meta_run$batch_id, "_results.jsonl"))
invisible(anthropic(b$results_url) |> req_perform(path = raw_file))
parsed <- lapply(readLines(raw_file, warn = FALSE), \(l) fromJSON(l, simplifyVector = FALSE))

`%||%` <- function(a, b) if (is.null(a)) b else a
num <- function(x) if (is.null(x)) NA else x
post_of <- function(id) posts$post[match(sub("^(card|src)_", "", id), posts$id)]
answer <- function(m) {
  text <- Filter(\(blk) blk$type == "text", m$content)
  # The answer is the last text block
  if (m$stop_reason == "end_turn" && length(text) > 0) tryCatch(fromJSON(text[[length(text)]]$text, simplifyVector = FALSE),
                                                                error = \(e) NULL) else NULL
}
usage_cols <- function(m) tibble(stop_reason = m$stop_reason, model_used = m$model,
                                 input_tokens = num(m$usage$input_tokens),
                                 cache_write_tokens = num(m$usage$cache_creation_input_tokens),
                                 cache_read_tokens = num(m$usage$cache_read_input_tokens),
                                 output_tokens = num(m$usage$output_tokens))

cards <- Filter(\(r) startsWith(r$custom_id, "card_"), parsed)
srcs <- Filter(\(r) startsWith(r$custom_id, "src_"), parsed)

rows <- lapply(cards, function(r) {
  post <- post_of(r$custom_id)
  base <- tibble(post = post, result = r$result$type)
  if (r$result$type != "succeeded") return(list(report = base))
  m <- r$result$message
  ans <- answer(m)
  report <- bind_cols(base, tibble(attack_hc = ans$attack_hc %||% NA_character_, reason = ans$reason %||% NA_character_,
                                   n_incidents = length(ans$incidents %||% list()), n_totals = length(ans$totals %||% list())),
                      usage_cols(m))
  inc <- lapply(seq_along(ans$incidents), function(k) {
    flat <- lapply(ans$incidents[[k]], \(v) if (is.list(v)) paste(unlist(v), collapse = "; ") else if (is.null(v)) NA else v)
    as_tibble(c(list(post = post, incident_k = k), flat))
  })
  tot <- lapply(seq_along(ans$totals), function(k) {
    x <- ans$totals[[k]]
    tibble(post = post, total_k = k, country = x$country, organisation = x$organisation, measure = x$measure,
           count = x$count, period_start = x$period_start %||% NA_character_, as_of = x$as_of %||% NA_character_)
  })
  list(report = report, incidents = bind_rows(inc), totals = bind_rows(tot))
})
source_rows <- bind_rows(lapply(srcs, function(r) {
  base <- tibble(post = post_of(r$custom_id), result = r$result$type)
  if (r$result$type != "succeeded") return(base)
  ans <- answer(r$result$message)
  if (is.null(ans)) return(bind_cols(base, usage_cols(r$result$message)))
  bind_cols(base, as_tibble(lapply(ans, \(v) v %||% NA)), usage_cols(r$result$message))
}))

reports <- bind_rows(lapply(rows, `[[`, "report")) |> mutate(run_id = meta_run$run_id, batch_id = meta_run$batch_id)
incidents <- bind_rows(lapply(rows, `[[`, "incidents"))
totals <- bind_rows(lapply(rows, `[[`, "totals"))
write_csv(reports, paste0(stem, "_reports.csv"), na = "")
write_csv(incidents, paste0(stem, "_incidents.csv"), na = "")
write_csv(totals, paste0(stem, "_totals.csv"), na = "")
write_csv(source_rows, paste0(stem, "_source.csv"), na = "")

tok <- bind_rows(select(reports, input_tokens:output_tokens), select(source_rows, input_tokens:output_tokens))
cost <- with(tok, (sum(input_tokens, na.rm = TRUE) * price$input + sum(cache_write_tokens, na.rm = TRUE) * price$cache_write +
                     sum(cache_read_tokens, na.rm = TRUE) * price$cache_read + sum(output_tokens, na.rm = TRUE) * price$output) /
              1e6 * price$batch)
print(count(reports, result, stop_reason, attack_hc))
message(sprintf("%d posts coded yes, %d incident cards, %d totals. Cost $%.2f (batch prices).",
                sum(reports$attack_hc == "yes", na.rm = TRUE), nrow(incidents), nrow(totals), cost))
