# 19_live_code.R
#
# Live map, step 2 (Read and code): the candidates of the newest run of
# R/18_live_pull.R are screened by title, read, and coded with the pilot's own
# system prompt and output schema (docs/data/prompt.txt and schema.json, the
# files the card maker uses), unchanged.
#
#   1. Title screen. Candidates that are not English ReliefWeb reports go to the
#      model in lists of up to 150 headlines (with the feed's short summary when
#      there is one). It returns the ones that may report an attack on health
#      care; when unsure it keeps the item. This only decides what is read; the
#      codebook decides what counts.
#   2. Reading. ReliefWeb reports are read from their page text (50 words or
#      more, as in the pilot). A news link is fetched with Anthropic's web fetch
#      tool, which keeps each site's rules for AI tools; a site that refuses is
#      recorded as "could not be read" and nothing else is tried. Social media
#      links are not fetched.
#   3. Coding. One request per report: the system prompt, the schema enforced as
#      structured output, effort medium, as in the card maker.
#
# Model claude-opus-5-5, API version 2026-10-21, standard (not batch) requests,
# several at a time. Spending stops at --max-usd: work is sent in small waves,
# and a wave is sent only if its estimated cost still fits.
#
# Needs ANTHROPIC_API_KEY (~/.Renviron, or a GitHub secret).
#
# Usage, from the project/ folder:
#   Rscript R/19_live_code.R --screen               title screen only (a few cents)
#   Rscript R/19_live_code.R --estimate             cost of reading what passed; sends nothing
#   Rscript R/19_live_code.R --run --max-usd 3      screen if needed, then read and code
#
# Appends to (pushed; titles, links and codes only, no report text):
#   data/processed/live/reads.csv   one row per report read or tried: source, status, code, cost
#   data/processed/live/cards.csv   one row per incident card
#   data/processed/live/runs.csv    one row per run: counts and cost
#   data/processed/live/seen.csv    links already screened or read (kept 30 days)

suppressPackageStartupMessages(library(dplyr))
library(readr)
library(purrr)
library(stringr)
library(httr2)
suppressPackageStartupMessages(library(jsonlite))

# ---- Settings ---------------------------------------------------------------

args <- commandArgs(trailingOnly = TRUE)
mode <- intersect(c("--screen", "--estimate", "--run"), args)
if (length(mode) != 1) stop("Give one of --screen, --estimate, --run.")
max_usd <- if ("--max-usd" %in% args) as.numeric(args[which(args == "--max-usd") + 1]) else 3

model <- "claude-opus-5-5"
api_version <- "2026-10-21"
max_tokens <- 16000
wave <- 8                     # requests sent at a time
fetch_tokens <- 20000         # most of a page the fetch tool returns
price <- list(input = 4, output = 20, cache_write = 5, cache_read = 0.20)   # $ per million tokens

out_dir <- "data/processed/live"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
runs <- sort(list.dirs("data/raw/live", recursive = FALSE))
if (length(runs) == 0) stop("No run of R/18_live_pull.R found in data/raw/live/.")
run_dir <- runs[length(runs)]
run_id <- basename(run_dir)
cand <- readRDS(file.path(run_dir, "candidates.rds"))
screened_file <- file.path(run_dir, "screened.rds")

# The pilot's prompt and schema, exactly as the card maker sends them
system_prompt <- paste(readLines("../docs/data/prompt.txt", warn = FALSE), collapse = "\n")
schema_raw <- as.character(minify(paste(readLines("../docs/data/schema.json", warn = FALSE), collapse = "\n")))
card_fields <- names(fromJSON(schema_raw, simplifyVector = FALSE)$properties$incidents$items$properties)

cost_of <- function(u) {
  if (is.null(u)) return(0)
  n <- function(x) if (is.null(x)) 0 else x
  (n(u$input_tokens) * price$input + n(u$cache_creation_input_tokens) * price$cache_write +
     n(u$cache_read_input_tokens) * price$cache_read + n(u$output_tokens) * price$output) / 1e6
}
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a
js <- function(x) as.character(toJSON(x, auto_unbox = TRUE))

key <- Sys.getenv("ANTHROPIC_API_KEY")
api <- function(body) {
  request("https://api.anthropic.com/v1/messages") |>
    req_headers(`x-api-key` = key, `anthropic-version` = api_version, .redact = "x-api-key") |>
    req_body_raw(body, type = "application/json") |>
    req_timeout(900) |>
    req_retry(max_tries = 4, is_transient = \(r) resp_status(r) %in% c(429, 500, 502, 503, 529),
              backoff = \(i) 20 * i) |>
    req_error(is_error = \(r) FALSE)
}
# Sends requests a few at a time; returns parsed answers (or list(error = ...))
send_all <- function(bodies) {
  if (key == "") stop("ANTHROPIC_API_KEY is not set.")
  resps <- req_perform_parallel(map(bodies, api), on_error = "continue", max_active = wave, progress = FALSE)
  map(resps, function(r) {
    if (inherits(r, "error")) return(list(error = conditionMessage(r)))
    b <- tryCatch(resp_body_json(r), error = \(e) list(error = "unreadable answer"))
    if (resp_status(r) != 200) return(list(error = paste(resp_status(r), b$error$message %||% ""), usage = NULL))
    b
  })
}
answer_text <- function(m) {
  t <- Filter(\(blk) identical(blk$type, "text"), m$content %||% list())
  if (length(t) == 0) NA_character_ else t[[length(t)]]$text
}

# ---- 1. Title screen --------------------------------------------------------

screen_prompt <- paste(
  "Below are numbered headlines from news outlets and humanitarian sources, in any language, each with the",
  "outlet's short summary when there is one. Return the numbers of every item that may report a specific",
  "incident in which health care was attacked or obstructed: violence, threats, damage, looting, occupation,",
  "arrest or kidnapping affecting health facilities, health workers, patients, ambulances or other health",
  "transport, or medical supplies, in armed conflict, unrest or political violence, anywhere in the world.",
  "Also keep items that give counts of such attacks. Leave out general health news, disease outbreaks,",
  "ordinary crime and accidents with no link to conflict or unrest, and items that mention a hospital only",
  "as the place the wounded were taken. When unsure, keep the item.")
screen_schema <- '{"type":"object","properties":{"keep":{"type":"array","items":{"type":"integer"}}},"required":["keep"],"additionalProperties":false}'

screen <- function(cand) {
  todo <- which(cand$route == "screen")
  cand$keep <- cand$route == "read"
  if (length(todo) == 0) return(list(cand = cand, cost = 0))
  chunks <- split(todo, ceiling(seq_along(todo) / 150))
  bodies <- map(chunks, function(idx) {
    lines <- sprintf("%d. %s%s", seq_along(idx), cand$title[idx],
                     ifelse(is.na(cand$summary[idx]) | cand$summary[idx] == "", "",
                            paste0(" — ", str_trunc(cand$summary[idx], 200))))
    sprintf('{"model":"%s","max_tokens":4000,"output_config":{"effort":"low","format":{"type":"json_schema","schema":%s}},"messages":[{"role":"user","content":%s}]}',
            model, screen_schema, js(paste0(screen_prompt, "\n\n", paste(lines, collapse = "\n"))))
  })
  answers <- send_all(bodies)
  cost <- sum(map_dbl(answers, \(a) cost_of(a$usage)))
  for (k in seq_along(chunks)) {
    a <- answers[[k]]
    keep <- tryCatch(unlist(fromJSON(answer_text(a))$keep), error = \(e) NULL)
    if (is.null(a$error) && !is.null(keep)) {
      cand$keep[chunks[[k]][keep[keep >= 1 & keep <= length(chunks[[k]])]]] <- TRUE
    } else {
      cand$keep[chunks[[k]]] <- TRUE    # the screen failed: keep the whole list
      message("Title screen failed for one list; all of it is kept: ", a$error %||% "no answer")
    }
  }
  message(sprintf("Title screen: %d headlines, %d kept. Cost $%.2f.", length(todo), sum(cand$keep[todo]), cost))
  list(cand = cand, cost = cost)
}

if (mode == "--screen" || (mode == "--run" && !file.exists(screened_file))) {
  s <- screen(cand)
  cand <- s$cand
  attr(cand, "screen_cost") <- s$cost
  saveRDS(cand, screened_file)
  if (mode == "--screen") quit(save = "no")
}
if (!file.exists(screened_file)) stop("Run --screen first.")
cand <- readRDS(screened_file)
screen_cost <- attr(cand, "screen_cost") %||% 0

# ---- What will be read ------------------------------------------------------

no_fetch_hosts <- "(^|\\.)(facebook\\.com|fb\\.com|fb\\.watch|instagram\\.com|tiktok\\.com|x\\.com|twitter\\.com|youtube\\.com|youtu\\.be|linkedin\\.com|threads\\.net|t\\.me)$"
host_of <- function(u) str_remove(str_match(u, "^https?://([^/:?#]+)")[, 2], "^www\\.")
words_of <- function(x) lengths(strsplit(str_squish(coalesce(x, "")), " "))

todo <- cand |>
  filter(keep) |>
  mutate(how = case_when(kind == "reliefweb" & words_of(text) >= 50 ~ "text",
                         kind == "reliefweb" ~ "too short",
                         str_detect(coalesce(host_of(url), ""), no_fetch_hosts) ~ "social link",
                         TRUE ~ "fetch"),
         # ReliefWeb first (full text, cheapest), then feeds, then GDELT; newest first
         order = match(kind, c("reliefweb", "feed", "gdelt"))) |>
  arrange(order, desc(published))

# Rough cost of one report: page text twice for a link (fetch, then reading),
# about 4,000 tokens for an unknown page, and 1,000 output tokens
prompt_tokens <- nchar(system_prompt) / 4
est_one <- function(how, text) {
  page <- ifelse(how == "text", nchar(coalesce(text, "")) / 4, 4000)
  read <- (page + 200) * price$input + prompt_tokens * price$cache_read + 1000 * price$output
  fetch <- ifelse(how == "fetch", (page + 700) * price$input + 60 * price$output, 0)
  (read + fetch) / 1e6
}
todo$est <- ifelse(todo$how %in% c("text", "fetch"), est_one(todo$how, todo$text), 0)

if (mode == "--estimate") {
  print(count(todo, kind, how))
  message(sprintf("About $%.2f to read and code all %d reports (ReliefWeb $%.2f, links $%.2f); %d reports fit in $%.2f.",
                  sum(todo$est), sum(todo$est > 0),
                  sum(todo$est[todo$how == "text"]), sum(todo$est[todo$how == "fetch"]),
                  sum(cumsum(todo$est) <= max_usd & todo$est > 0), max_usd))
  quit(save = "no")
}

# ---- 2 and 3. Read and code -------------------------------------------------

fetch_body <- function(url) {
  sprintf('{"model":"%s","max_tokens":2000,"output_config":{"effort":"low"},"tools":[{"type":"web_fetch_20250910","name":"web_fetch","max_uses":1,"max_content_tokens":%d}],"messages":[{"role":"user","content":%s}]}',
          model, fetch_tokens,
          js(paste0("Fetch this web page once with the web fetch tool: ", url,
                    "\nDo not follow links from it. When it has been fetched, reply with the single word: done.")))
}
read_body <- function(content_json) {
  sprintf('{"model":"%s","max_tokens":%d,"system":[{"type":"text","text":%s,"cache_control":{"type":"ephemeral"}}],"output_config":{"effort":"medium","format":{"type":"json_schema","schema":%s}},"messages":[{"role":"user","content":%s}]}',
          model, max_tokens, js(system_prompt), schema_raw, content_json)
}
header <- function(r, type) {
  paste0("Title: ", r$title, "\nType: ", type, "\nSource: ", r$outlet, "\nDate: ", coalesce(r$published, "not given"),
         if (!is.na(r$country)) paste0("\nCountry (ReliefWeb primary country): ", r$country) else "")
}
# What the fetch tool returned: list(text=, title=) or list(pdf=, title=) or list(error=)
fetched <- function(a) {
  if (!is.null(a$error)) return(list(error = paste("request failed:", a$error)))
  blk <- Filter(\(b) identical(b$type, "web_fetch_tool_result"), a$content %||% list())
  if (length(blk) == 0) return(list(error = "not fetched"))
  r <- blk[[1]]$content
  if (identical(r$type, "web_fetch_tool_result_error")) return(list(error = r$error_code %||% "unavailable"))
  src <- r$content$source
  if (identical(src$type, "base64") && identical(src$media_type, "application/pdf"))
    return(list(pdf = src$data, title = r$content$title %||% ""))
  if (identical(src$type, "text") && !is.null(src$data)) {
    if (words_of(src$data) < 40) return(list(error = "little_text"))
    return(list(text = src$data, title = r$content$title %||% ""))
  }
  list(error = "unsupported_content_type")
}

reads <- list(); cards <- list(); spent <- screen_cost
row_base <- function(r) tibble(run_id = run_id, kind = r$kind, outlet = r$outlet, outlet_country = r$outlet_country,
                               outlet_type = r$outlet_type, ownership = r$ownership, language = r$language,
                               url = r$url, title = r$title, published = r$published, report_country = r$country)
for (r in split(filter(todo, est == 0), seq_len(sum(todo$est == 0)))) {
  reads[[length(reads) + 1]] <- row_base(r) |> mutate(status = r$how, cost_usd = 0)
}

work <- filter(todo, est > 0)
i <- 1
stopped <- 0
while (i <= nrow(work)) {
  w <- work[i:min(i + wave - 1, nrow(work)), ]
  if (spent + sum(w$est) > max_usd) { stopped <- nrow(work) - i + 1; break }
  i <- i + nrow(w)

  # Fetch the links of this wave
  page <- vector("list", nrow(w)); fcost <- numeric(nrow(w))
  f_idx <- which(w$how == "fetch")
  if (length(f_idx) > 0) {
    fa <- send_all(map(w$url[f_idx], fetch_body))
    for (k in seq_along(f_idx)) { page[[f_idx[k]]] <- fetched(fa[[k]]); fcost[f_idx[k]] <- cost_of(fa[[k]]$usage) }
  }
  # Code what could be read
  contents <- map_chr(seq_len(nrow(w)), function(k) {
    r <- w[k, ]
    if (r$how == "text") return(js(paste0(header(r, r$format), "\n\nPage text:\n", r$text)))
    p <- page[[k]]
    if (!is.null(p$error)) return(NA_character_)
    if (!is.null(p$pdf)) {
      return(as.character(toJSON(list(
        list(type = "document", source = list(type = "base64", media_type = "application/pdf", data = p$pdf)),
        list(type = "text", text = paste0("The report is the attached PDF file.\n", header(r, "PDF document")))),
        auto_unbox = TRUE)))
    }
    js(paste0(header(r, "News article"), "\n\nPage text:\n", p$text))
  })
  ok <- which(!is.na(contents))
  ra <- vector("list", nrow(w))
  if (length(ok) > 0) ra[ok] <- send_all(map(contents[ok], read_body))

  for (k in seq_len(nrow(w))) {
    r <- w[k, ]
    a <- ra[[k]]
    cost <- fcost[k] + cost_of(a$usage)
    spent <- spent + cost
    if (is.null(a)) {
      reads[[length(reads) + 1]] <- row_base(r) |> mutate(status = paste("could not be read:", page[[k]]$error), cost_usd = cost)
      next
    }
    ans <- if (is.null(a$error) && identical(a$stop_reason, "end_turn")) tryCatch(fromJSON(answer_text(a), simplifyVector = FALSE), error = \(e) NULL) else NULL
    if (is.null(ans)) {
      reads[[length(reads) + 1]] <- row_base(r) |> mutate(status = paste("no answer:", a$error %||% a$stop_reason %||% ""), cost_usd = cost)
      next
    }
    reads[[length(reads) + 1]] <- row_base(r) |>
      mutate(status = "coded", attack_hc = ans$attack_hc %||% NA_character_, reason = ans$reason %||% NA_character_,
             n_incidents = length(ans$incidents %||% list()),
             words = if (r$how == "text") words_of(r$text) else if (!is.null(page[[k]]$text)) words_of(page[[k]]$text) else NA_integer_,
             cost_usd = cost)
    for (j in seq_along(ans$incidents)) {
      x <- ans$incidents[[j]]
      flat <- map(card_fields, \(f) { v <- x[[f]]; if (is.null(v)) NA else if (is.list(v)) paste(unlist(v), collapse = "; ") else v })
      names(flat) <- card_fields
      cards[[length(cards) + 1]] <- bind_cols(row_base(r) |> select(run_id, url), tibble(incident_k = j), as_tibble(flat))
    }
  }
  message(sprintf("%d of %d reports done; $%.2f spent.", i - 1, nrow(work), spent))
}

# ---- Save -------------------------------------------------------------------

append_csv <- function(x, file) {
  if (nrow(x) == 0) return(invisible())
  if (file.exists(file)) x <- bind_rows(read_csv(file, show_col_types = FALSE, col_types = cols(.default = "c")),
                                        mutate(x, across(everything(), as.character)))
  write_csv(x, file, na = "")
}
reads_df <- bind_rows(reads)
cards_df <- bind_rows(cards)
append_csv(reads_df, file.path(out_dir, "reads.csv"))
append_csv(cards_df, file.path(out_dir, "cards.csv"))

# Links screened out or read are not looked at again; those left over by the
# spending limit are, if a later run still finds them
left <- if (stopped > 0) tail(work$key, stopped) else character()
seen_new <- tibble(key = setdiff(cand$key[cand$route == "read" | cand$route == "screen"], left),
                   seen = format(Sys.Date()))
seen_file <- file.path(out_dir, "seen.csv")
seen <- if (file.exists(seen_file)) read_csv(seen_file, show_col_types = FALSE, col_types = "cc") else tibble(key = character(), seen = character())
bind_rows(seen, seen_new) |> distinct(key, .keep_all = TRUE) |>
  filter(as.Date(seen) >= Sys.Date() - 30) |> write_csv(seen_file)

sources <- read_csv(file.path(run_dir, "sources.csv"), show_col_types = FALSE)
run_row <- tibble(run_id = run_id, finished = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
                  candidates = nrow(cand), screened = sum(cand$route == "screen"), kept = sum(cand$keep),
                  read = sum(reads_df$status == "coded"),
                  unreadable = sum(str_detect(reads_df$status, "^could not be read|^social link")),
                  left_by_limit = stopped, coded_yes = sum(reads_df$attack_hc %in% "yes"), cards = nrow(cards_df),
                  sources_ok = sum(sources$status == "ok"), sources_failed = sum(sources$status != "ok"),
                  cost_usd = round(spent, 2))
append_csv(run_row, file.path(out_dir, "runs.csv"))
if (nrow(reads_df) > 0) print(count(reads_df, kind, status))
message(sprintf("Run %s: %d reports coded, %d said yes, %d cards; %d could not be read; %d left by the $%.2f limit. Cost $%.2f.",
                run_id, run_row$read, run_row$coded_yes, run_row$cards, run_row$unreadable, stopped, max_usd, spent))
