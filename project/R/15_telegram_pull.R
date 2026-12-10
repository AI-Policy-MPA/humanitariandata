# 15_telegram_pull.R
#
# Social media pilot, step 1: collect the 2022 posts of public Telegram channels
# run by Ukrainian authorities and aid groups, keep the posts that mention
# hospitals, ambulances or medics, and draw a simple random sample of 50.
#
# Source: Telegram's public web preview of each channel (t.me/s/<channel>), which
# anyone can open without an account. It shows each post's text, date, views,
# whether it was edited or forwarded, and what media it carries. Telegram's own
# search on these pages reaches back only about a year and a half, so every 2022
# post of each channel is read page by page (20 posts a page) and filtered here.
# One request every 1.5 seconds; pages are cached, so a rerun sends nothing.
#
# Channels: each is either linked from the organisation's own website or carries
# Telegram's verified badge (column `verified_by`). The State Emergency Service
# and the National Police are listed but not read: each posted far more in 2022
# than the others (see --plan), and reading them would have taken about 840 more pages.
#
# Writes
#   data/raw/telegram/pages/<channel>_<before>.html   cached pages (local only)
#   data/raw/telegram/posts_2022.csv                  every 2022 post read, with text (local only)
#   data/raw/telegram/sample_text.csv                 the 50 sampled posts with text (local only)
#   data/processed/telegram_ukr_2022_channels.csv     channels, how each was verified, posts read
#   data/processed/telegram_ukr_2022_sample.csv       the 50 sampled posts: metadata and link, no text
#
# Post text stays local, as the ReliefWeb text does: it belongs to the channels.
#
# Usage, from the project/ folder:
#   Rscript R/15_telegram_pull.R --plan   finds each channel's 2022 range and counts pages; reads no posts
#   Rscript R/15_telegram_pull.R          reads the 2022 posts and draws the sample

suppressPackageStartupMessages(library(dplyr))
library(readr)
library(stringr)
library(purrr)
library(httr2)
library(xml2)

args <- commandArgs(trailingOnly = TRUE)
plan_only <- "--plan" %in% args

raw_dir <- "data/raw/telegram"
page_dir <- file.path(raw_dir, "pages")
dir.create(page_dir, recursive = TRUE, showWarnings = FALSE)
tz_kyiv <- "Europe/Kiev"
year <- 2022
sample_n <- 50
seed <- 20221231
pause <- 1.5   # seconds between requests

# ---- Channels -----------------------------------------------------------------
# verified_by: where the handle was checked on 10 Dec 2026
channels <- tribble(
  ~handle,               ~organisation,                                      ~kind,                ~read, ~verified_by,
  "mozofficial",         "Ministry of Health of Ukraine",                    "national ministry",  TRUE,  "linked from moz.gov.ua; Telegram verified badge",
  "UkrainianRedCross",   "Ukrainian Red Cross Society",                      "aid organisation",   TRUE,  "linked from redcross.org.ua; Telegram verified badge",
  "pgo_gov_ua",          "Office of the Prosecutor General of Ukraine",      "national prosecutor", TRUE, "linked from gp.gov.ua; Telegram verified badge",
  "synegubov",           "Head of the Kharkiv Regional Military Administration", "regional administration", TRUE, "linked from kharkivoda.gov.ua",
  "kharkivoda",          "Kharkiv Regional Military Administration",         "regional administration", TRUE, "linked from kharkivoda.gov.ua",
  "khersonskaODA",       "Kherson Regional Military Administration",         "regional administration", TRUE, "linked from khoda.gov.ua",
  "dsns_telegram",       "State Emergency Service of Ukraine",               "national emergency service", FALSE, "Telegram verified badge (dsns.gov.ua refused the request)",
  "UA_National_Police",  "National Police of Ukraine",                       "national police",    FALSE, "linked from npu.gov.ua; Telegram verified badge"
)

# ---- Words that mark a post about health care -----------------------------------
# Ukrainian stems (and a few Russian and English words), matched without case.
health_terms <- c(
  hospital  = "лікарн|шпитал|госпітал|больниц|hospital",
  facility  = "медзаклад|медичн\\w* заклад|заклад\\w* охорони здоров|амбулатор|поліклінік|пологов\\w* будин|медичн\\w* центр|медцентр|диспансер|аптек",
  ambulance = "швидк\\w* (медичн\\w* )?допомог|карет\\w* швидк|ambulance|скор\\w* помощ",
  medics    = "медик|медпрацівник|медичн\\w* працівник|медсестр|фельдшер|лікар(?!н)|парамедик"
)

# ---- Reading one page -----------------------------------------------------------
last_request <- Sys.time() - 10
fetch_page <- function(handle, before = NULL) {
  file <- file.path(page_dir, sprintf("%s_%s.html", handle, if (is.null(before)) "latest" else before))
  if (file.exists(file) && !is.null(before)) return(read_file(file))
  wait <- pause - as.numeric(difftime(Sys.time(), last_request, units = "secs"))
  if (wait > 0) Sys.sleep(wait)
  req <- request(paste0("https://t.me/s/", handle)) |>
    req_user_agent("Mozilla/5.0 (compatible; research script reading public channel previews)") |>
    req_timeout(30) |>
    req_error(is_error = \(resp) FALSE)
  if (!is.null(before)) req <- req_url_query(req, before = before)
  resp <- req_perform(req)
  last_request <<- Sys.time()
  if (resp_status(resp) != 200) {
    stop("t.me answered ", resp_status(resp), " for ", handle, " before ", before,
         ". Stopping; rerun later (cached pages are kept).")
  }
  html <- resp_body_string(resp)
  if (!is.null(before)) write_file(html, file)
  html
}

node_text <- function(nodes, xpath) {
  map_chr(nodes, \(n) { x <- xml_find_first(n, xpath); if (inherits(x, "xml_missing")) NA_character_ else xml_text(x) })
}
node_attr <- function(nodes, xpath, attr) {
  map_chr(nodes, \(n) { x <- xml_find_first(n, xpath); if (inherits(x, "xml_missing")) NA_character_ else xml_attr(x, attr) })
}
has_node <- function(nodes, xpath) map_lgl(nodes, \(n) length(xml_find_all(n, xpath)) > 0)
cls <- function(x) sprintf("contains(concat(' ', normalize-space(@class), ' '), ' %s ')", x)

# Views are shown as "1.3K" or "2M"
parse_views <- function(x) {
  n <- suppressWarnings(as.numeric(str_remove(x, "[KM]$")))
  round(n * case_when(str_ends(x, "K") ~ 1e3, str_ends(x, "M") ~ 1e6, TRUE ~ 1))
}

parse_page <- function(html) {
  html <- str_replace_all(html, "<br\\s*/?>", "\n")
  doc <- read_html(html)
  msgs <- xml_find_all(doc, sprintf("//div[%s and @data-post]", cls("tgme_widget_message")))
  if (length(msgs) == 0) return(tibble())
  text_xp <- sprintf(".//div[%s and not(ancestor::*[%s])]", cls("tgme_widget_message_text"), cls("tgme_widget_message_reply"))
  links <- map(msgs, \(n) {
    a <- xml_find_all(n, paste0(text_xp, "//a[@href]"))
    href <- xml_attr(a, "href")
    href[!str_detect(href, "^https?://t\\.me/|^\\?q=")]
  })
  tibble(
    post = xml_attr(msgs, "data-post"),
    handle = str_remove(post, "/.*$"),
    post_id = as.integer(str_remove(post, "^.*/")),
    datetime_utc = node_attr(msgs, sprintf(".//a[%s]/time", cls("tgme_widget_message_date")), "datetime"),
    text = str_squish(str_replace_all(node_text(msgs, text_xp), "\n+", " \n ")),
    views = parse_views(node_text(msgs, sprintf(".//span[%s]", cls("tgme_widget_message_views")))),
    edited = str_detect(coalesce(node_text(msgs, sprintf(".//span[%s]", cls("tgme_widget_message_meta"))), ""), "edited"),
    forwarded_from = node_text(msgs, sprintf(".//*[%s]", cls("tgme_widget_message_forwarded_from_name"))),
    forwarded_link = node_attr(msgs, sprintf(".//a[%s]", cls("tgme_widget_message_forwarded_from_name")), "href"),
    author_signature = node_text(msgs, sprintf(".//*[%s]", cls("tgme_widget_message_from_author"))),
    is_reply = has_node(msgs, sprintf(".//*[%s]", cls("tgme_widget_message_reply"))),
    photos = map_int(msgs, \(n) length(xml_find_all(n, sprintf(".//a[%s]", cls("tgme_widget_message_photo_wrap"))))),
    videos = map_int(msgs, \(n) length(xml_find_all(n, sprintf(".//*[%s or %s]", cls("tgme_widget_message_video_player"),
                                                                     cls("tgme_widget_message_roundvideo_player"))))),
    document = has_node(msgs, sprintf(".//*[%s]", cls("tgme_widget_message_document"))),
    link_preview = node_attr(msgs, sprintf(".//a[%s]", cls("tgme_widget_message_link_preview")), "href"),
    media_not_shown = has_node(msgs, sprintf(".//*[%s]", cls("message_media_not_supported"))),
    external_links = map_chr(links, \(h) if (length(h) == 0) NA_character_ else paste(unique(h), collapse = " ")),
    external_domains = map_chr(links, \(h) {
      d <- unique(str_remove(str_match(h, "^https?://([^/]+)")[, 2], "^www\\."))
      d <- d[!is.na(d)]
      if (length(d) == 0) NA_character_ else paste(d, collapse = "; ")
    })
  ) |>
    mutate(datetime_kyiv = as.POSIXct(substr(datetime_utc, 1, 19), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC") |>
             format(tz = tz_kyiv, usetz = FALSE),
           date = as.Date(substr(datetime_kyiv, 1, 10)))
}

# Date of the newest post before a given post number (NA if none)
date_before <- function(handle, before) {
  p <- parse_page(fetch_page(handle, before))
  if (nrow(p) == 0) return(as.Date(NA))
  p$date[which.max(p$post_id)]
}

# Smallest `before` whose newest earlier post falls on or after `day`
find_before <- function(handle, day, hi) {
  lo <- 1
  while (hi - lo > 1) {
    mid <- (lo + hi) %/% 2
    d <- date_before(handle, mid)
    if (!is.na(d) && d >= day) hi <- mid else lo <- mid
  }
  hi
}

range_of <- function(handle) {
  latest <- parse_page(fetch_page(handle))
  top <- max(latest$post_id) + 1
  start <- find_before(handle, as.Date(sprintf("%d-01-01", year)), top)
  end <- find_before(handle, as.Date(sprintf("%d-01-01", year + 1)), top)
  tibble(handle, latest_post = top - 1, before_start = start, before_end = end,
         approx_posts = end - start, approx_pages = ceiling((end - start) / 20))
}

# ---- 1. The 2022 range of each channel ---------------------------------------------

ranges_file <- file.path(raw_dir, "ranges_2022.csv")
if (file.exists(ranges_file)) {
  ranges <- read_csv(ranges_file, show_col_types = FALSE)
} else {
  ranges <- map(channels$handle, \(h) { message("Range: ", h); range_of(h) }) |> list_rbind()
  write_csv(ranges, ranges_file)
}
print(left_join(select(channels, handle, read), ranges, by = "handle"), n = Inf)
if (plan_only) quit(save = "no")

# ---- 2. Every 2022 post of the channels that are read --------------------------------

read_year <- function(handle) {
  r <- ranges[ranges$handle == handle, ]
  before <- r$before_end
  out <- list()
  repeat {
    p <- parse_page(fetch_page(handle, before))
    if (nrow(p) == 0) break
    out[[length(out) + 1]] <- filter(p, format(date, "%Y") == as.character(year))
    if (min(p$date) < as.Date(sprintf("%d-01-01", year))) break
    before <- min(p$post_id)
    if (length(out) %% 25 == 0) message("  ", handle, ": ", sum(map_int(out, nrow)), " posts so far, back to ", min(p$date))
  }
  list_rbind(out) |> distinct(post, .keep_all = TRUE)
}

posts <- map(channels$handle[channels$read], \(h) { message("Reading ", h); read_year(h) }) |>
  list_rbind() |>
  mutate(url = paste0("https://t.me/", post))
# One column per group of health terms: does the post text mention it?
for (k in names(health_terms)) {
  posts[[k]] <- str_detect(coalesce(posts$text, ""), regex(health_terms[[k]], ignore_case = TRUE))
}
posts <- mutate(posts, mentions_health = hospital | facility | ambulance | medics)
write_csv(posts, file.path(raw_dir, "posts_2022.csv"))

# ---- 3. The sample ----------------------------------------------------------------------

pool <- filter(posts, mentions_health)
set.seed(seed)
sample_posts <- slice_sample(pool, n = sample_n) |> arrange(date, handle, post_id)
write_csv(select(sample_posts, post, url, handle, date, datetime_kyiv, text), file.path(raw_dir, "sample_text.csv"))

meta <- sample_posts |>
  left_join(select(channels, handle, organisation, kind), by = "handle") |>
  mutate(n_words = str_count(coalesce(text, ""), "\\S+")) |>
  select(post, url, handle, organisation, kind, date, datetime_kyiv, n_words, views, edited, forwarded_from,
         forwarded_link, author_signature, is_reply, photos, videos, document, link_preview, media_not_shown,
         external_domains, hospital, facility, ambulance, medics)
write_csv(meta, "data/processed/telegram_ukr_2022_sample.csv", na = "")

chan_out <- channels |>
  left_join(ranges, by = "handle") |>
  left_join(posts |> group_by(handle) |>
              summarise(posts_2022 = n(), mention_health = sum(mentions_health), .groups = "drop"),
            by = "handle") |>
  left_join(count(sample_posts, handle, name = "in_sample"), by = "handle") |>
  mutate(in_sample = coalesce(in_sample, 0L), url = paste0("https://t.me/", handle)) |>
  select(handle, url, organisation, kind, verified_by, read, approx_posts_2022 = approx_posts,
         posts_2022, mention_health, in_sample)
write_csv(chan_out, "data/processed/telegram_ukr_2022_channels.csv", na = "")

message(sprintf("2022 posts read: %s; mention health care: %s; sampled: %d (seed %d).",
                format(nrow(posts), big.mark = ","), format(nrow(pool), big.mark = ","), nrow(sample_posts), seed))
print(select(chan_out, handle, posts_2022, mention_health, in_sample))
