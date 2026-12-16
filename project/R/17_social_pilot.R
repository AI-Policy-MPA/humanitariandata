# 17_social_pilot.R
#
# Social media pilot, step 3: what the 50 sampled Telegram posts (R/15) and the
# model's reading of them (R/16) can tell OCHA, on three questions.
#
#  1. Made by AI, or real? What the metadata of a public post can show. Telegram's
#     public preview gives the channel, the time, views, an "edited" mark, whether the
#     post was forwarded, and the media. The photos of the sampled posts are
#     downloaded as the preview serves them and checked for camera metadata (EXIF),
#     editing metadata (XMP, IPTC) and content credentials (C2PA). Videos are not
#     checked. The text itself is not tested for AI writing.
#  2. Where did the information come from? The account (all six channels belong to
#     Ukrainian public bodies, checked against their official websites in R/15),
#     whether the post was forwarded and from where, the source the post names, and
#     where the events took place (the model's second question in R/16).
#  3. Can it answer the same questions as the ReliefWeb cards? For each question on
#     the card, the share of cards that answer it, for posts and for the Ukraine 2022
#     ReliefWeb run; and the cards from posts matched to the SHCC record within a day
#     in the same oblast, against the probability of matching by coincidence, as in R/11.
#
# Inputs
#   data/processed/telegram_ukr_2022_sample.csv, _channels.csv   (R/15)
#   data/raw/telegram/pages/*.html                                cached channel pages (R/15), for photo addresses
#   data/raw/telegram/posts_2022.csv                              all 2022 posts read (R/15), for the pool size
#   data/processed/llm_runs/posts_ukr_2022_<run>_*.csv            the model's reading (R/16)
#   data/processed/llm_runs/extract_ukr_2022_<run>_*.csv          the ReliefWeb run (R/09)
#   data/raw/hdx_ukr/2016-2026-ukr-...xlsx                        the SHCC record (R/03)
#
# Writes
#   data/raw/telegram/media/                                     photos as served (not pushed)
#   output/social_ukr_2022/social_posts.csv                       one row per post: metadata and model codes, no text
#   output/social_ukr_2022/social_photos.csv                      one row per photo: metadata markers found
#   output/social_ukr_2022/social_questions.csv                   each card question: share answered, posts and ReliefWeb
#   output/social_ukr_2022/social_match.csv                       cards from posts matched to SHCC, and by coincidence
#   output/social_ukr_2022/social_view.html, social_sources.html  the panel on toolkit.html (R/13)
#
# Run from the project/ folder after R/16 --collect:
#   Rscript R/17_social_pilot.R

suppressPackageStartupMessages(library(dplyr))
library(readr)
library(readxl)
library(stringr)
library(purrr)
library(httr2)
library(xml2)
suppressPackageStartupMessages(library(jsonlite))
source("R/countries.R")

out_dir <- "output/social_ukr_2022"
media_dir <- "data/raw/telegram/media"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(media_dir, recursive = TRUE, showWarnings = FALSE)
cty <- pick_country("ukr")
pause <- 1.5
chatgpt_release <- as.Date("2022-11-30")   # OpenAI, "Introducing ChatGPT", 30 Nov 2022

fmt_n <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
pct <- function(x) if_else(is.na(x), "–", paste0(round(100 * x), "%"))
esc <- function(x) {
  x <- str_replace_all(as.character(x), "&", "&amp;")
  x <- str_replace_all(x, "<", "&lt;")
  x <- str_replace_all(x, ">", "&gt;")
  str_replace_all(x, '"', "&quot;")
}
nz <- function(x) !is.na(x) & x != ""
`%|%` <- function(a, b) ifelse(is.na(a), b, a)

# ---- Inputs ------------------------------------------------------------------------------

sample_meta <- read_csv("data/processed/telegram_ukr_2022_sample.csv", show_col_types = FALSE,
                        col_types = cols(forwarded_from = "c", forwarded_link = "c", author_signature = "c",
                                         external_domains = "c"))
channels <- read_csv("data/processed/telegram_ukr_2022_channels.csv", show_col_types = FALSE)
all_posts <- read_csv("data/raw/telegram/posts_2022.csv", show_col_types = FALSE,
                      col_select = c(post, handle, date, mentions_health))

latest <- function(pattern) {
  f <- list.files("data/processed/llm_runs", pattern = pattern, full.names = TRUE)
  if (length(f) == 0) stop("No file matches ", pattern, ". Run R/16_code_posts_llm.R --collect first.")
  max(f)
}
post_stem <- sub("_reports\\.csv$", "", latest("^posts_ukr_2022_\\d{8}_\\d{6}_reports\\.csv$"))
p_reports <- read_csv(paste0(post_stem, "_reports.csv"), show_col_types = FALSE)
p_inc <- read_csv(paste0(post_stem, "_incidents.csv"), show_col_types = FALSE,
                  col_types = cols(incident_date = "c", incident_month = "c", .default = col_guess()))
p_src <- read_csv(paste0(post_stem, "_source.csv"), show_col_types = FALSE)
rw_stem <- sub("_reports\\.csv$", "", latest("^extract_ukr_2022_\\d{8}_\\d{6}_reports\\.csv$"))
rw_reports <- read_csv(paste0(rw_stem, "_reports.csv"), show_col_types = FALSE, col_types = cols(rw_id = "c"))
rw_inc <- read_csv(paste0(rw_stem, "_incidents.csv"), show_col_types = FALSE,
                   col_types = cols(rw_id = "c", incident_date = "c", incident_month = "c", .default = col_guess()))

# ---- 1. Photos: what metadata the public preview serves -------------------------------------

# Photo addresses of each sampled post, from the cached channel pages
page_files <- list.files("data/raw/telegram/pages", pattern = "\\.html$", full.names = TRUE)
photo_urls <- function(post) {
  handle <- str_extract(post, "^[^/]+")
  files <- page_files[startsWith(basename(page_files), paste0(handle, "_"))]
  for (f in files) {
    raw <- read_file(f)
    if (!str_detect(raw, fixed(sprintf('data-post="%s"', post)))) next
    msg <- xml_find_first(read_html(raw), sprintf("//div[contains(@class,'tgme_widget_message ') and @data-post='%s']", post))
    style <- xml_attr(xml_find_all(msg, ".//a[contains(@class,'tgme_widget_message_photo_wrap')]"), "style")
    return(str_match(style, "url\\('([^']+)'\\)")[, 2])
  }
  character()
}
photos <- map(sample_meta$post, \(p) tibble(post = p, url = photo_urls(p))) |>
  list_rbind() |>
  filter(!is.na(url)) |>
  mutate(file = file.path(media_dir, paste0(str_replace_all(post, "/", "_"), "_", row_number(), ".",
                                            coalesce(str_extract(url, "(?<=\\.)(jpg|jpeg|png|webp)$"), "jpg"))))

# Download each photo once, as served; stop on any answer other than 200
for (i in seq_len(nrow(photos))) {
  if (file.exists(photos$file[i])) next
  resp <- request(photos$url[i]) |>
    req_user_agent("Mozilla/5.0 (compatible; research script reading public channel previews)") |>
    req_error(is_error = \(r) FALSE) |>
    req_perform()
  if (resp_status(resp) != 200) stop("Photo download returned HTTP ", resp_status(resp), "; stopping.")
  writeBin(resp_body_raw(resp), photos$file[i])
  Sys.sleep(pause)
}

# Markers of each kind of metadata in the file's bytes
has_bytes <- function(bytes, pattern) length(grepRaw(pattern, bytes, fixed = TRUE)) > 0
photos <- photos |>
  mutate(
    bytes = map_dbl(file, file.size),
    info = map(file, function(f) {
      b <- readBin(f, "raw", file.size(f))
             tibble(exif = has_bytes(b, as.raw(c(0x45, 0x78, 0x69, 0x66, 0, 0))),          # "Exif" and two zero bytes
             xmp = has_bytes(b, charToRaw("http://ns.adobe.com/xap/1.0/")) | has_bytes(b, charToRaw("x:xmpmeta")),
             iptc = has_bytes(b, charToRaw("Photoshop 3.0")),
             c2pa = has_bytes(b, charToRaw("c2pa")) | has_bytes(b, charToRaw("jumb")))
    })
  ) |>
  tidyr::unnest(info)
write_csv(select(photos, post, file = file, bytes, exif, xmp, iptc, c2pa) |> mutate(file = basename(file)),
          file.path(out_dir, "social_photos.csv"))

# ---- 2. One row per post: metadata, the model's cards and its reading of the source -----------

first_card <- p_inc |> group_by(post) |> summarise(cards = n(), .groups = "drop")
posts <- sample_meta |>
  left_join(select(channels, handle, verified_by), by = "handle") |>
  left_join(select(p_reports, post, attack_hc, reason, n_incidents, n_totals), by = "post") |>
  left_join(select(p_src, post, source_stated, source_kind, event_place, event_in_ukraine, language), by = "post") |>
  left_join(count(photos, post, name = "photos_checked"), by = "post") |>
  left_join(photos |> group_by(post) |> summarise(any_marker = any(exif | xmp | iptc | c2pa), .groups = "drop"),
            by = "post") |>
  mutate(
    photos_checked = coalesce(photos_checked, 0L),
    media = photos > 0 | videos > 0 | coalesce(document, FALSE),
    forwarded = nz(forwarded_from),
    before_chatgpt = as.Date(date) < chatgpt_release,
    ai_call = "no call possible"
  )
write_csv(select(posts, -reason, -source_stated), file.path(out_dir, "social_posts.csv"), na = "")

# ---- 3. The card's questions: posts against the ReliefWeb run ---------------------------------

answered <- function(inc) {
  inc |> transmute(
    `Date, to the day` = nz(incident_date) & date_basis %in% c("stated", "worked_out"),
    `Town or village` = nz(settlement),
    `Facility named` = nz(facility_name),
    `Whether anyone was killed` = any_death %in% c("yes", "no"),
    `Number killed or injured` = if_any(c(hw_killed, hw_injured, patients_killed, patients_injured,
                                          others_killed, others_injured), \(x) !is.na(x)),
    `Weapon` = !weapon %in% c("not_stated", NA),
    `Force named` = nz(perpetrator_name),
    `Intent, as reported` = !intent_as_reported %in% c("not_stated", NA),
    `A sign of intent` = nz(intent_signs),
    `Effect on care` = !service_impact %in% c("not_stated", NA)
  )
}
rw_yes <- rw_reports$rw_id[rw_reports$attack_hc %in% "yes"]
rw_cards <- rw_inc |> filter(rw_id %in% rw_yes, str_to_lower(country) == "ukraine")
p_yes <- p_reports$post[p_reports$attack_hc %in% "yes"]
p_cards <- p_inc |> filter(post %in% p_yes)
questions <- tibble(question = names(answered(rw_cards)),
                    posts = map_dbl(answered(p_cards), mean),
                    reliefweb = map_dbl(answered(rw_cards), mean),
                    posts_n = nrow(p_cards), reliefweb_n = nrow(rw_cards))
write_csv(questions, file.path(out_dir, "social_questions.csv"))

# ---- 4. Cards from posts against the SHCC record, within a day, as in R/11 -----------------------

to_date <- function(x) {
  x <- as.character(x)
  out <- suppressWarnings(as.Date(substr(x, 1, 10), optional = TRUE))
  num <- suppressWarnings(as.numeric(x))
  use_num <- is.na(out) & !is.na(num)
  out[use_num] <- as.Date(floor(num[use_num]), origin = "1899-12-30")
  out
}
shcc <- suppressMessages(read_excel(current_file(cty), sheet = 1, col_types = "text")) |>
  filter(!str_detect(Date, "^#")) |>
  transmute(date = to_date(Date), area = cty$admin1(`Admin 1`)) |>
  filter(!is.na(area), date >= as.Date("2021-11-01"), date <= as.Date("2023-02-28")) |>
  mutate(s_idx = row_number(), t = as.numeric(date))
ev <- p_cards |>
  filter(str_to_lower(country) == "ukraine", nz(incident_date), date_basis %in% c("stated", "worked_out")) |>
  mutate(area = cty$admin1(admin1), d = as.Date(incident_date)) |>
  filter(!is.na(area), !is.na(d)) |>
  distinct(area, d, .keep_all = TRUE) |>        # one event per oblast and day, as in R/11
  mutate(event_id = row_number(), t = as.numeric(d))
greedy <- function(ev, sh, window = 1, shift = 0) {
  if (nrow(ev) == 0) return(0L)
  cand <- inner_join(transmute(ev, event_id, area, d = t + shift), transmute(sh, s_idx, area, s_t = t),
                     by = "area", relationship = "many-to-many") |>
    mutate(gap = abs(s_t - d)) |> filter(gap <= window) |> arrange(gap, event_id, s_idx)
  e_used <- integer(); s_used <- integer()
  for (i in seq_len(nrow(cand))) {
    if (!(cand$event_id[i] %in% e_used) && !(cand$s_idx[i] %in% s_used)) {
      e_used <- c(e_used, cand$event_id[i]); s_used <- c(s_used, cand$s_idx[i])
    }
  }
  length(e_used)
}
shifts <- c(-28, -21, -14, -7, 7, 14, 21, 28)
matched <- greedy(ev, shcc)
chance <- mean(map_int(shifts, \(s) greedy(ev, shcc, shift = s)))
match_out <- tibble(events = nrow(ev), matched = matched, share = matched / nrow(ev),
                    chance_matched = chance, chance_share = chance / nrow(ev),
                    rw_share = NA_real_, rw_chance = NA_real_)
rw_match <- read_csv(file.path(pilot_dir(cty), "llm_match.csv"), show_col_types = FALSE) |>
  filter(level == "day", window == 1)
match_out$rw_share <- rw_match$share_events_matched
match_out$rw_chance <- rw_match$chance_share_events_matched
write_csv(match_out, file.path(out_dir, "social_match.csv"))

# ---- 5. The panel on the toolkit page ------------------------------------------------------------

n <- nrow(posts)
k <- function(x) sum(x, na.rm = TRUE)
pool <- all_posts |> filter(format(as.Date(date), "%Y") == "2022")
read_ch <- channels |> filter(read)
src_kinds <- posts |> count(source_kind, sort = TRUE) |>
  mutate(label = str_replace_all(coalesce(source_kind, "no answer"), "_", " "),
         label = case_when(label == "the channel itself" ~ "the channel, in its own name",
                           label == "not stated" ~ "no source named", TRUE ~ label))
bar <- function(label, v, of, cls = "") {
  sprintf('<div class="sbar%s"><span class="sl">%s</span><span class="st"><i style="--w: %.1f%%"></i></span><span class="sv">%s</span></div>',
          cls, esc(label), 100 * v / max(of, 1), esc(v))
}
q_rows <- paste0(
  '<div class="qrow"><span class="ql">', esc(questions$question), "</span>",
  '<span class="qb"><i class="p" style="--w: ', round(100 * questions$posts), '%"></i><b>', pct(questions$posts), "</b></span>",
  '<span class="qb"><i class="r" style="--w: ', round(100 * questions$reliefweb), '%"></i><b>', pct(questions$reliefweb), "</b></span></div>",
  collapse = "\n")
fwd_names <- posts |> filter(forwarded) |> count(forwarded_from, sort = TRUE)
post_rows <- paste0(
  '<tr data-yes="', if_else(posts$attack_hc %in% "yes", "yes", "no"), '" data-fwd="', if_else(posts$forwarded, "yes", "no"),
  '" data-media="', if_else(posts$media, "yes", "no"), '">',
  '<td><a href="', esc(posts$url), '">', esc(posts$post), "</a></td>",
  "<td>", esc(posts$organisation), "</td>",
  '<td class="num">', format(as.Date(posts$date), "%e %b"), "</td>",
  '<td class="num">', posts$n_words, "</td>",
  "<td>", case_when(posts$photos > 0 & posts$videos > 0 ~ "photo, video", posts$photos > 0 ~ paste(posts$photos, "photo(s)"),
                    posts$videos > 0 ~ "video", posts$media ~ "file", TRUE ~ "–"), "</td>",
  "<td>", if_else(posts$forwarded, esc(posts$forwarded_from), "–"), "</td>",
  "<td>", esc(str_replace_all(coalesce(posts$source_kind, "–"), "_", " ")), "</td>",
  "<td>", esc(if_else(nz(posts$event_place), posts$event_place, "–")), "</td>",
  "<td>", esc(coalesce(posts$attack_hc, "–")), "</td>",
  '<td class="num">', coalesce(posts$n_incidents, 0), "</td></tr>",
  collapse = "\n")
chan_rows <- paste0(
  '<tr><td><a href="', esc(read_ch$url), '">@', esc(read_ch$handle), "</a></td><td>", esc(read_ch$organisation), "</td>",
  "<td>", esc(read_ch$verified_by), "</td>",
  '<td class="num">', fmt_n(read_ch$posts_2022), '</td><td class="num">', fmt_n(read_ch$mention_health),
  '</td><td class="num">', read_ch$in_sample, "</td></tr>", collapse = "\n")
not_read <- channels |> filter(!read)

ph_n <- nrow(photos)
ph_marker <- k(photos$exif | photos$xmp | photos$iptc | photos$c2pa)
ph_c2pa <- k(photos$c2pa)
ph_text <- if (ph_n == 0) "None of the sampled posts has a photo in the preview." else if (ph_marker == 0) {
  paste0("<b>", ph_n, "</b> photos in the posts, downloaded as the public preview serves them: none carries camera (EXIF), editing (XMP, IPTC) or content-credential (C2PA) metadata, so whatever the original files held cannot be checked.")
} else {
  paste0("<b>", ph_n, "</b> photos in the posts, downloaded as the public preview serves them: <b>", ph_marker,
         "</b> carry camera, editing or content-credential metadata (", ph_c2pa, " with content credentials, C2PA). Metadata of this kind can be added or removed, so it shows how a file was handled, not whether its content is real.")
}
lang_names <- c(uk = "Ukrainian", ru = "Russian", en = "English")
lang_tab <- sort(table(posts$language), decreasing = TRUE)
lang_text <- paste0(lang_names[names(lang_tab)] %|% names(lang_tab), " ", as.integer(lang_tab), collapse = ", ")
diffs <- questions |> mutate(d = posts - reliefweb)
more <- diffs$question[diffs$d >= 0.1]
less <- diffs$question[diffs$d <= -0.1]
q_text <- if (nrow(p_cards) < 20) {
  # Too few cards to compare shares: one card moves a share by 100 / n points
  paste0("With ", nrow(p_cards), " cards from posts, one card moves a share by ", round(100 / nrow(p_cards)),
         " points, so the bars show what the posts held, not a measured difference between the two sources.")
} else paste0(
  if (length(more) > 0) paste0("Cards from posts answer these more often than cards from ReliefWeb reports, by 10 points or more: ", str_to_lower(paste(more, collapse = "; ")), ". ") else "",
  if (length(less) > 0) paste0("They answer these less often: ", str_to_lower(paste(less, collapse = "; ")), ". ") else "",
  if (length(more) + length(less) == 0) "The two sources answer each question about as often. " else "",
  "With ", nrow(p_cards), " cards from posts, differences of a few cards move these shares a lot.")
cards_n <- nrow(p_cards)
yes_n <- length(p_yes)
in_ukr <- k(posts$event_in_ukraine == "yes")

view <- paste0('
<header class="vh">
  <p class="kicker">05 · Social media pilot</p>
  <h2 id="social-h"><span class="v1">', n, ' Telegram posts · Ukraine 2022</span>What a post&rsquo;s metadata shows, <em>and what its cards hold</em></h2>
  <p class="lede">', n, ' posts drawn at random from the ', fmt_n(nrow(pool)), ' posts that six official Ukrainian channels published in 2022, among the ', fmt_n(k(pool$mentions_health)),
  ' that mention a hospital, a health facility, an ambulance or medics. Each post was read by the model with the same frozen prompt as the ReliefWeb reports, and its metadata was checked for what it can say about AI and about origin.</p>
</header>
<div class="qgrid">
  <div class="panel q">
    <p class="plabel">Question 1 · Made by AI, or real?</p>
    <p class="qbig">', 0, ' <span>of ', n, '</span></p>
    <p class="qcap">posts where the metadata allows a call either way</p>
    <ul class="qlist">
      <li>', ph_text, '</li>
      <li><b>', k(posts$videos > 0), '</b> posts carry video, which was not checked; <b>', k(posts$edited), '</b> are marked as edited.</li>
      <li><b>', k(posts$before_chatgpt), '</b> of ', n, ' were posted before ChatGPT was released (30 Nov 2022). That makes AI writing less likely, not impossible.</li>
      <li>What can be checked is the account: all ', n, ' come from channels whose ownership was confirmed through the body&rsquo;s own website.</li>
    </ul>
  </div>
  <div class="panel q">
    <p class="plabel">Question 2 · Where did it come from?</p>
    <p class="qbig">', n, ' <span>of ', n, '</span></p>
    <p class="qcap">posted on the official channels of Ukrainian authorities and the Ukrainian Red Cross; Telegram shows no location for a post</p>
    <ul class="qlist">
      <li><b>', k(posts$forwarded), '</b> were forwarded from another channel', if (nrow(fwd_names) > 0) paste0(" (", esc(paste(head(fwd_names$forwarded_from, 4), collapse = "; ")), if (nrow(fwd_names) > 4) "; …" else "", ")") else "", '.</li>
      <li>The source each post names, as the model read it:</li>
    </ul>
    <div class="sbars">', paste(map_chr(seq_len(nrow(src_kinds)), \(i) bar(src_kinds$label[i], src_kinds$n[i], n)), collapse = ""), '</div>
    <p class="qcap">The events took place in Ukraine for <b>', in_ukr, '</b> of ', n, ' posts, by the model&rsquo;s reading. Languages: ', esc(lang_text), '.</p>
  </div>
  <div class="panel q">
    <p class="plabel">Question 3 · The same questions as the cards?</p>
    <p class="qbig">', cards_n, ' <span>cards</span></p>
    <p class="qcap">from the ', yes_n, ' of ', n, ' posts the model coded as describing a specific attack on health care</p>
    <ul class="qlist">
      <li>Matched to an SHCC incident in the same oblast within a day: <b>', match_out$matched, '</b> of ', match_out$events, ' attacks with a date to the day and an oblast (', pct(match_out$share), ', against a ', pct(match_out$chance_share), ' probability of matching by coincidence',
      '). ReliefWeb cards: ', pct(match_out$rw_share), ' (against ', pct(match_out$rw_chance), ').</li>
    </ul>
  </div>
</div>

<div class="block">
  <p class="kicker">Question 3 in detail</p>
  <h3>How often each question on the card is answered</h3>
  <p>Share of cards that answer each question: cards from the posts, and cards from the Ukraine 2022 ReliefWeb run (', fmt_n(nrow(rw_cards)), ' cards). ', q_text, '</p>
  <div class="qtable">
    <div class="qrow qh"><span></span><span><i class="p"></i> Telegram posts (', cards_n, ' cards)</span><span><i class="r"></i> ReliefWeb reports (', fmt_n(nrow(rw_cards)), ' cards)</span></div>
', q_rows, '
  </div>
  <p class="src">Data: social_questions.csv, social_match.csv (<code>R/17_social_pilot.R</code>)</p>
</div>

<div class="block">
  <p class="kicker">Every post</p>
  <h3>The ', n, ' posts, their metadata and the model&rsquo;s reading</h3>
  <div class="explore" id="soc-filter" role="group" aria-label="Filter posts">
    <div class="layers"><button type="button" data-f="all" aria-pressed="true">All</button><button type="button" data-f="yes" aria-pressed="false">Coded as an attack</button><button type="button" data-f="fwd" aria-pressed="false">Forwarded</button><button type="button" data-f="media" aria-pressed="false">With photo, video or file</button></div>
    <span class="count" id="soc-count" aria-live="polite">', n, ' of ', n, ' posts</span>
  </div>
  <div class="scroll" style="max-height: 520px"><table id="soc-table">
    <thead><tr><th>Post</th><th>Channel</th><th class="num">Date</th><th class="num">Words</th><th>Media</th><th>Forwarded from</th><th>Source named</th><th>Where</th><th>Attack</th><th class="num">Cards</th></tr></thead>
    <tbody>
', post_rows, '
    </tbody>
  </table></div>
  <p class="note">The post text is not republished here; each link opens the post on Telegram. "Source named" and "Where" are the model&rsquo;s reading of the post.</p>
</div>

<details class="more"><summary>How the posts were chosen</summary>
  <p>Six public channels of Ukrainian public bodies were read through Telegram&rsquo;s public web preview (<code>t.me/s/</code>), one page of 20 posts every ', pause, ' seconds, for every post dated 2022 (Kyiv time). A post enters the pool if its text mentions a hospital or health facility, an ambulance, or medics, in Ukrainian, Russian or English. ', n, ' posts were drawn from the pool at random (seed 20221231). ',
  if (nrow(not_read) > 0) paste0("Two more official channels were found but not read, to keep the download small: ", esc(paste0(not_read$organisation, " (@", not_read$handle, ", about ", fmt_n(round(not_read$approx_posts_2022, -2)), " posts in 2022 by their post numbers)", collapse = " and ")), ", against ", fmt_n(min(read_ch$posts_2022)), " to ", fmt_n(max(read_ch$posts_2022)), " for the six channels read.") else "", '</p>
  <div class="scroll"><table>
    <thead><tr><th>Channel</th><th>Organisation</th><th>How ownership was checked</th><th class="num">Posts in 2022</th><th class="num">Mention health care</th><th class="num">In the sample</th></tr></thead>
    <tbody>
', chan_rows, '
    </tbody>
  </table></div>
  <p class="note">Search on Telegram&rsquo;s preview does not reach back to 2022, so every 2022 post was read and the filter applied afterwards. The model was asked where each post says its information comes from with a separate short prompt (low effort, in <code>R/16_code_posts_llm.R</code>); it was not asked whether a post was written by AI, because text alone is not reliable evidence of that.</p>
</details>
<details class="more"><summary>Limits of the social media pilot</summary>
  <ul class="findings">
    <li><strong>Fifty posts from official channels.</strong> The sample shows what official posts hold. Posts by private or anonymous accounts, where the question of origin matters most, were not sampled.</li>
    <li><strong>Metadata cannot settle AI generation.</strong> The preview serves re-encoded photos and the text carries no file metadata; a call on AI generation would need the original files, content credentials added at capture, or a forensic check of the image itself.</li>
    <li><strong>The model read the text only.</strong> Photos and videos were not shown to it, and the codebook was checked on English reports, not on posts in Ukrainian or Russian.</li>
    <li><strong>Small numbers.</strong> With ', match_out$events, ' attacks with a date to the day and an oblast, the match with SHCC is a first look, not a measure.</li>
  </ul>
</details>
')
write_file(view, file.path(out_dir, "social_view.html"))
write_file(paste0('    <li>Telegram public channel previews (<code>t.me/s/</code>) of ', esc(paste(paste0("@", read_ch$handle), collapse = ", ")),
                  ', posts dated 2022, read ', format(max(file.mtime(page_files)), "%e %B %Y"), '. OpenAI, "Introducing ChatGPT," 30 November 2022.</li>'),
           file.path(out_dir, "social_sources.html"))

message(sprintf("Posts: %d; coded yes: %d; cards: %d. Photos checked: %d, with metadata markers: %d.",
                n, yes_n, cards_n, ph_n, ph_marker))
message(sprintf("Matched to SHCC within a day: %d of %d (by coincidence %.1f).", match_out$matched, match_out$events, match_out$chance_matched))
print(questions)
