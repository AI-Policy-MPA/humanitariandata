# 18_live_pull.R
#
# Live map, step 1 (Collect): candidate reports of the last few days, from three
# kinds of source.
#
#   ReliefWeb API v2   every report posted in the period, any country, with its
#                      page text. Needs the approved app name RELIEFWEB_APPNAME.
#   GDELT DOC 2.0 API  a worldwide news index in 65 languages: links, titles,
#                      outlet, language and outlet country only. Free, no key; it
#                      asks for at most one request every 5 seconds.
#   News feeds         the RSS feeds listed in data/live_sources.csv (outlets in
#                      every region, of different ownership, and UN and NGO
#                      sources): links, titles and the feeds' own short summaries.
#
# A feed or API that refuses or fails is skipped and counted, never retried in
# another way. Article text is read later (R/19), only through Anthropic's web
# fetch tool, which follows each site's rules for AI tools.
#
# Candidates already seen in an earlier run (data/processed/live/seen.csv) are
# dropped. ReliefWeb reports in English go on only if they mention health care
# near a word of harm (the same terms as R/05_reliefweb_combine.R); every other
# candidate is screened by its title in R/19.
#
# Writes:
#   data/raw/live/<run>/candidates.rds   candidates with ReliefWeb text and feed
#                                        summaries (not pushed: the text belongs
#                                        to its sources)
#   data/raw/live/<run>/sources.csv      what each source returned this run
#
# Run from the project/ folder:
#   Rscript R/18_live_pull.R             the last 2 days (the daily job)
#   Rscript R/18_live_pull.R --days 7    the last 7 days

suppressPackageStartupMessages(library(dplyr))
library(readr)
library(purrr)
library(stringr)
library(httr2)
library(xml2)
suppressPackageStartupMessages(library(jsonlite))

# ---- Settings ---------------------------------------------------------------

args <- commandArgs(trailingOnly = TRUE)
days <- if ("--days" %in% args) as.integer(args[which(args == "--days") + 1]) else 2L
run_id <- format(Sys.time(), "%Y%m%d_%H%M%S", tz = "UTC")
since <- Sys.time() - days * 86400
agent <- "humanitarian-data-research (attacks on health care monitor; R httr2)"

appname <- Sys.getenv("RELIEFWEB_APPNAME")
if (!nzchar(appname)) stop("RELIEFWEB_APPNAME is not set (~/.Renviron, or a GitHub secret).")

raw_dir <- file.path("data/raw/live", run_id)
dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)
seen_file <- "data/processed/live/seen.csv"

# Health and harm terms, as in R/05_reliefweb_combine.R
health_terms <- c("hospital", "clinic", "ambulanc", "medic", "health ?care", "health facilit",
                  "health cent", "health work", "health personnel", "doctor", "nurse",
                  "paramedic", "pharmac", "maternity", "polyclinic")
harm_terms <- c("attack", "shell", "strike", "struck", "bomb", "missile", "rocket", "destroy",
                "damag", "hit", "shot", "shoot", "kill", "injur", "loot", "occup", "seiz")
health_re <- paste0("\\b(", paste(health_terms, collapse = "|"), ")")
harm_re <- paste0("\\b(", paste(harm_terms, collapse = "|"), ")")
near_re <- paste0(health_re, "[^.]{0,80}", harm_re, "|", harm_re, "[^.]{0,80}", health_re)

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a
log_source <- list()
note <- function(source, status, n) {
  log_source[[length(log_source) + 1]] <<- tibble(source = source, status = status, items = n)
  message(sprintf("%-32s %-10s %d", source, status, n))
}

# Same link from two sources: compare without scheme, "www.", query or trailing slash
norm_url <- function(u) {
  u |> str_remove("^https?://") |> str_remove("^www\\.") |> str_remove("[?#].*$") |> str_remove("/+$") |> str_to_lower()
}

# ---- ReliefWeb --------------------------------------------------------------

rw_fields <- c("title", "body", "date.original", "date.created", "source.name", "format.name",
               "language.code", "primary_country.name", "primary_country.iso3", "url", "origin")
rw_query <- list(
  fields = list(include = rw_fields),
  filter = list(field = "date.created",
                value = list(from = format(since, "%Y-%m-%dT%H:%M:%S+00:00", tz = "UTC"))),
  sort = list("date.created:desc"),
  limit = 1000
)
rw_pages <- list()
offset <- 0
repeat {
  resp <- tryCatch(
    request("https://api.reliefweb.int/v2/reports") |>
      req_url_query(appname = appname) |>
      req_user_agent(agent) |>
      req_body_json(c(rw_query, list(offset = offset)), auto_unbox = TRUE) |>
      req_retry(max_tries = 3) |>
      req_perform() |>
      resp_body_json(),
    error = \(e) { message("ReliefWeb: ", conditionMessage(e)); NULL })
  if (is.null(resp)) break
  rw_pages <- c(rw_pages, resp$data)
  offset <- offset + resp$count
  if (resp$count == 0 || offset >= resp$totalCount) break
  Sys.sleep(1)
}
one_name <- function(x) if (length(x) == 0) NA_character_ else paste(map_chr(x, \(e) e$name %||% NA_character_), collapse = "; ")
reliefweb <- map(rw_pages, function(r) {
  f <- r$fields
  tibble(kind = "reliefweb",
         outlet = one_name(f$source),
         outlet_country = NA_character_, outlet_type = "ReliefWeb", ownership = NA_character_,
         language = paste(unlist(map(f$language %||% list(), "code")), collapse = "; "),
         url = f$url %||% NA_character_,
         origin = f$origin %||% NA_character_,
         title = str_squish(f$title %||% ""),
         published = substr(f$date$original %||% f$date$created %||% NA_character_, 1, 10),
         format = one_name(f$format),
         country = f$primary_country$name %||% NA_character_,
         summary = NA_character_,
         text = f$body %||% NA_character_)
}) |> list_rbind()
note("ReliefWeb", if (length(rw_pages) > 0) "ok" else "none", nrow(reliefweb))

# ---- GDELT ------------------------------------------------------------------

# One query: health care words inside articles GDELT tags as armed conflict.
# GDELT searches English translations of articles in all its languages.
gdelt_query <- '(hospital OR clinic OR ambulance OR paramedic OR medics OR "health worker" OR "health facility") theme:ARMEDCONFLICT'
gdelt <- tibble()
for (attempt in 1:3) {
  resp <- tryCatch(
    request("https://api.gdeltproject.org/api/v2/doc/doc") |>
      req_url_query(query = gdelt_query, mode = "artlist", maxrecords = 250, format = "json",
                    sort = "datedesc", timespan = paste0(min(days, 7), "d")) |>
      req_user_agent(agent) |>
      req_error(is_error = \(r) FALSE) |>
      req_perform(),
    error = \(e) NULL)
  if (!is.null(resp) && resp_status(resp) == 200) {
    arts <- tryCatch(fromJSON(resp_body_string(resp))$articles, error = \(e) NULL)
    if (!is.null(arts) && NROW(arts) > 0) {
      gdelt <- as_tibble(arts) |>
        transmute(kind = "gdelt", outlet = domain, outlet_country = sourcecountry, outlet_type = "news (GDELT)",
                  ownership = NA_character_, language, url, origin = NA_character_, title = str_squish(title),
                  published = paste0(substr(seendate, 1, 4), "-", substr(seendate, 5, 6), "-", substr(seendate, 7, 8)),
                  format = "News", country = NA_character_, summary = NA_character_, text = NA_character_)
    }
    break
  }
  Sys.sleep(20 * attempt)   # GDELT answers 429 when asked too often; wait and ask again
}
note("GDELT", if (nrow(gdelt) > 0) "ok" else "unavailable", nrow(gdelt))

# ---- News feeds -------------------------------------------------------------

feeds <- read_csv("data/live_sources.csv", show_col_types = FALSE)
item_text <- function(node, xpath) {
  x <- xml_find_first(node, xpath)
  if (inherits(x, "xml_missing")) NA_character_ else str_squish(xml_text(x))
}
read_feed <- function(f) {
  resp <- tryCatch(request(f$feed_url) |> req_user_agent(agent) |> req_timeout(20) |>
                     req_error(is_error = \(r) FALSE) |> req_perform(), error = \(e) NULL)
  if (is.null(resp)) { note(f$name, "no answer", 0); return(NULL) }
  if (resp_status(resp) != 200) { note(f$name, paste("HTTP", resp_status(resp)), 0); return(NULL) }
  doc <- tryCatch(read_xml(resp_body_raw(resp)), error = \(e) NULL)
  if (is.null(doc)) { note(f$name, "not a feed", 0); return(NULL) }
  doc <- xml_ns_strip(doc)
  items <- xml_find_all(doc, "//item | //entry")
  out <- map(items, function(it) {
    link <- item_text(it, "./link")
    if (is.na(link) || link == "") link <- xml_attr(xml_find_first(it, "./link"), "href")
    when <- item_text(it, "./pubDate | ./published | ./updated | ./date")
    tibble(title = item_text(it, "./title"), url = link,
           summary = str_trunc(str_squish(gsub("<[^>]+>", " ", item_text(it, "./description | ./summary"))), 400),
           when = when)
  }) |> list_rbind()
  if (nrow(out) == 0) { note(f$name, "empty", 0); return(NULL) }
  when_t <- parse_date_time_any(out$when)
  out$published <- format(when_t, "%Y-%m-%d")
  out <- out[(is.na(when_t) | when_t >= since) & !is.na(out$url), ]
  note(f$name, "ok", nrow(out))
  out |> transmute(kind = "feed", outlet = f$name, outlet_country = f$country, outlet_type = f$type,
                   ownership = f$ownership, language = f$language, url, origin = NA_character_, title,
                   published, format = "News", country = NA_character_, summary, text = NA_character_)
}
# Dates in feeds come as RFC 822 ("Tue, 16 Dec 2026 10:00:00 GMT") or ISO 8601
parse_date_time_any <- function(x) {
  x <- str_replace(x, "\\s+(GMT|UTC|Z)$", " +0000")
  iso <- suppressWarnings(as.POSIXct(substr(x, 1, 19), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC"))
  rfc <- suppressWarnings(as.POSIXct(x, format = "%a, %d %b %Y %H:%M:%S %z", tz = "UTC"))
  rfc2 <- suppressWarnings(as.POSIXct(substr(x, 1, 25), format = "%a, %d %b %Y %H:%M:%S", tz = "UTC"))
  coalesce(iso, rfc, rfc2)
}
news <- map(seq_len(nrow(feeds)), \(i) read_feed(feeds[i, ])) |> list_rbind()

# ---- Combine ----------------------------------------------------------------

cand <- bind_rows(reliefweb, gdelt, news) |>
  filter(!is.na(url), nzchar(title)) |>
  mutate(key = norm_url(url)) |>
  distinct(key, .keep_all = TRUE)

seen <- if (file.exists(seen_file)) read_csv(seen_file, show_col_types = FALSE, col_types = "cc") else tibble(key = character(), seen = character())
n_all <- nrow(cand)
cand <- filter(cand, !key %in% seen$key)
n_new <- nrow(cand)

# English ReliefWeb reports: keyword rule on the page text. Everything else: title screen in R/19.
text_lc <- str_to_lower(paste(cand$title, coalesce(cand$text, "")))
cand <- cand |>
  mutate(english = kind == "reliefweb" & str_detect(language, "\\ben\\b"),
         keyword = str_detect(text_lc, near_re),
         route = case_when(english & keyword ~ "read",
                           english ~ "drop",
                           TRUE ~ "screen")) |>
  filter(route != "drop")

saveRDS(cand, file.path(raw_dir, "candidates.rds"))
write_csv(bind_rows(log_source), file.path(raw_dir, "sources.csv"))
message(sprintf("\nRun %s, last %d days: %d candidates, %d new; %d to read, %d to screen by title.",
                run_id, days, n_all, n_new,
                sum(cand$route == "read"), sum(cand$route == "screen")))
