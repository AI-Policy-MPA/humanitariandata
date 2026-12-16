# Data

What each file in `data/processed/` holds. The original downloads in `data/raw/` are not in the repository: the ReliefWeb report text belongs to its sources, and the earlier SHCC releases are public on HDX and downloaded by `R/07_download_shcc_versions.R`. The exception is the three current SHCC files the results use, in `data/raw/hdx_<iso3>/` (Insecurity Insight, CC BY-SA, from HDX, each with a `_retrieved.txt` record of its source and download date): HDX replaces these files in place and keeps no earlier copy. `R/03_download_shcc.R` replaces them with HDX's newest file.

## ReliefWeb reports on Ukraine, 2022 to 2026

Every report on [ReliefWeb](https://reliefweb.int) whose primary country is Ukraine, dated 1 January 2022 to 28 October 2026, downloaded through the ReliefWeb API (version 2) on 28 October 2026 (`R/02_reliefweb_pull.R`, `R/05_reliefweb_combine.R`). One row per report, with identifiers, dates, sources, titles, links and screening flags. The report text is not included.

| Year | Reports | English | English, 50+ words of page text | ...and mention health care | ...and a health term near a harm word |
|---|---|---|---|---|---|
| 2022 | 4,122 | 4,066 | 3,458 | 1,583 | 562 |
| 2023 | 2,196 | 2,170 | 1,960 | 758 | 294 |
| 2024 | 2,200 | 2,050 | 1,859 | 712 | 314 |
| 2025 | 1,525 | 1,402 | 1,155 | 408 | 168 |
| 2026 (to 28 Oct) | 1,019 | 940 | 718 | 300 | 104 |
| **Total** | **11,062** | **10,628** | **9,150** | **3,761** | **1,442** |

Source: `../output/reliefweb_ukr_2022_2026_summary.csv`. A report can describe an attack on health care only if it mentions health care, so the 1,583 reports of 2022 and the 408 of 2025 in the fifth column are the ones the model read (README, results 4 and 9).

| File | What it is |
|---|---|
| `reliefweb_ukr_2022_2026_reports.csv` | All 11,062 reports, one row each (columns below) |

## ReliefWeb reports on Syria, 2022 to 2026

The same download for Syria (`R/02_reliefweb_pull.R`, `R/05_reliefweb_combine.R syr 2022 2026`): every report whose primary country is Syria, dated 1 January 2022 to 2 December 2026, downloaded on 2 December 2026. Same columns as the Ukraine file.

| Year | Reports | English | English, 50+ words of page text | ...and mention health care | ...and a health term near a harm word |
|---|---|---|---|---|---|
| 2022 | 1,508 | 1,487 | 1,177 | 431 | 85 |
| 2023 | 1,837 | 1,806 | 1,557 | 663 | 243 |
| 2024 | 1,447 | 1,358 | 1,190 | 454 | 121 |
| 2025 | 1,324 | 1,236 | 969 | 368 | 101 |
| 2026 (to 2 Dec) | 803 | 781 | 583 | 187 | 37 |
| **Total** | **6,919** | **6,668** | **5,476** | **2,103** | **587** |

Source: `../output/reliefweb_syr_2022_2026_summary.csv`. The 663 reports of 2023 and the 368 of 2025 that mention health care are the ones the model read for the Syria pilot (README, results 6 and 9). File: `reliefweb_syr_2022_2026_reports.csv` (all 6,919 reports).

Columns of `reliefweb_ukr_2022_2026_reports.csv`:

| Column | Meaning |
|---|---|
| `rw_id` | ReliefWeb report id; the report is at `https://reliefweb.int/node/<rw_id>` |
| `date_original` | The report's own date |
| `date_created` | Date the report was posted on ReliefWeb |
| `title` | Report title |
| `source`, `source_name` | Publishing organisations, short and full names, separated by "; " |
| `format` | ReliefWeb content type, such as News and Press Release or Situation Report |
| `language` | Language codes, separated by "; " |
| `theme` | ReliefWeb themes, separated by "; " |
| `countries` | ISO3 codes of every country the report is tagged with |
| `url` | The report's ReliefWeb page |
| `origin` | The source's own page for the report, where given |
| `file_urls` | Attachments, usually PDFs, separated by "; " |
| `n_words_body` | Words of page text on ReliefWeb |
| `n_files` | Number of attachments |
| `year` | Year of `date_original` |
| `english` | Tagged English |
| `words_50` | At least 50 words of page text |
| `health_mention` | The title or page text mentions health care at least once (hospital, clinic, ambulance, medical, health care, health facility, health worker, doctor, nurse, paramedic, pharmacy, maternity and similar) |
| `health_near_harm` | A health term in the same sentence as a harm word (attack, shelling, strike, missile, destroyed, damaged, killed, injured, looted, occupied and similar), within 80 characters |
| `same_title_source_date` | Number of reports with the same title, source and date; above 1 when a report may have been posted twice |

The exact word lists are in `R/05_reliefweb_combine.R`.

## Totals quoted in ReliefWeb reports

`reliefweb_quoted_totals.csv` (`R/10_quoted_totals.R`): totals of attacks on health care in Ukraine quoted in English ReliefWeb reports dated 9 March 2022 to 24 February 2023, found with a fixed text pattern. 95 rows from 93 reports: 79 attributed to WHO, 2 to Insecurity Insight and its partners, 14 with no organisation stated. One row per report, organisation and measure, with the largest count quoted.

| Column | Meaning |
|---|---|
| `rw_id`, `date_original`, `date_created`, `source`, `url` | The report, as above |
| `organisation` | Whose total it is: WHO, Insecurity Insight and partners, or not stated |
| `measure` | Attacks on health care, or attacks on health facilities |
| `qualifier` | "at least", "more than", "over" or "some", where the report says so |
| `count` | The total quoted |

## The model runs

`llm_runs/` (`R/09_code_reports_llm.R`) holds the answers of the model (`claude-opus-5-5`, effort medium, Message Batches API) for each report it read. The model applied the screening codebook (`../docs/codebook_screen_v1.md`) and the extraction codebook (`../docs/codebook_extract_v2.md`) to each report's title and page text.

| Run | Reports | Codebooks | Coded `yes` | Incidents | Totals |
|---|---|---|---|---|---|
| `extract_ukr_2022_20261202_222807_*` (2 Dec 2026) | 1,583 English 2022 reports on Ukraine that mention health care | screen v1, extract v2 | 122 | 176 | 434 |
| `extract_syr_2023_20261202_222853_*` (2 Dec 2026) | 663 English 2023 reports on Syria that mention health care | screen v1, extract v2 | 25 | 39 | 83 |
| `extract_ukr_2025_20261216_135541_*` (16 Dec 2026) | 408 English 2025 reports on Ukraine that mention health care | screen v1, extract v2 | 56 | 79 | 121 |
| `extract_syr_2025_20261216_135547_*` (16 Dec 2026) | 368 English 2025 reports on Syria that mention health care | screen v1, extract v2 | 35 | 43 | 33 |
| `posts_ukr_2022_20261210_124106_*` (10 Dec 2026) | 50 Ukrainian Telegram posts of 2022 that mention health care (`R/16_code_posts_llm.R`, below) | screen v1, extract v2 | 6 | 6 | 0 |

Each run has these files:

| File | What it is |
|---|---|
| `_reports.csv` | One row per report: `attack_hc` (does the report describe at least one specific attack on health care, yes or no), the model's one-sentence `reason`, the number of incidents and totals it listed, and the tokens used |
| `_incidents.csv` | One row per incident in a `yes` report: the fields of the extraction codebook (date and how it was dated, country, first-level area, settlement, facility, what was hit and how, who was harmed, weapon, perpetrator, intent as reported and signs of intent, effect on care, whether the report states it as fact or as an allegation, and a short summary written by the model) |
| `_totals.csv` | One row per running total the model found in a report: organisation, measure, count and period |
| `_prompt.txt`, `_schema.json` | The exact instructions and output format sent with every report |
| `_batch.json` | The batch settings: model, effort, API version, the codebooks used and their checksums; the cost follows from the tokens in `_reports.csv` |

The Telegram run (`posts_ukr_2022_*`) used the prompt and output schema of the Ukraine run unchanged (named in its `_batch.json`), so it has no `_prompt.txt` or `_schema.json` of its own. It adds `_source.csv`, one row per post from a second, shorter request: the source the post names (`source_stated`, `source_kind`), where the events took place (`event_place`, `event_in_ukraine`) and the post's language. That request's instructions are in `_batch.json` (`source_prompt`) and its output format in `_source_schema.json`. The 100 requests cost $0.38.

## Telegram posts, Ukraine 2022

`telegram_ukr_2022_channels.csv` and `telegram_ukr_2022_sample.csv` (`R/15_telegram_pull.R`): the official Telegram channels of the social media pilot and the 50 posts drawn from them. Every 2022 post of six channels was read from Telegram's public web preview (`https://t.me/s/<channel>`) on 10 December 2026: 12,751 posts, of which 2,115 mention a hospital, a health facility, an ambulance or medics (the search terms are in `R/15_telegram_pull.R`). The 50 posts were drawn at random from these 2,115 (seed 20221231). The post text and photos are not included; each post's link opens it on Telegram.

| Column (channels) | Meaning |
|---|---|
| `handle`, `url`, `organisation`, `kind` | The channel and the body that runs it |
| `verified_by` | How the channel was confirmed as the body's own: linked from its website, Telegram's verified badge, or both |
| `read` | Whether its posts were read; the State Emergency Service and the National Police were not |
| `approx_posts_2022` | Posts in 2022, estimated from the first and last post numbers of the year |
| `posts_2022`, `mention_health`, `in_sample` | Posts read, posts that mention health care, posts in the sample |

| Column (sample) | Meaning |
|---|---|
| `post`, `url`, `handle`, `organisation`, `kind` | The post (`<channel>/<number>`), its link and its channel |
| `date`, `datetime_kyiv` | When it was posted, in Kyiv time |
| `n_words` | Words of post text |
| `views` | Views shown on 10 December 2026, not at the time |
| `edited`, `is_reply` | Marked as edited after posting; a reply to another post |
| `forwarded_from`, `forwarded_link` | The channel or account it was forwarded from, if any |
| `author_signature` | Author's name shown under the post (empty for all 50) |
| `photos`, `videos`, `document`, `link_preview`, `media_not_shown` | Media attached, as the preview shows them |
| `external_domains` | Websites linked in the post |
| `hospital`, `facility`, `ambulance`, `medics` | Which group of health terms the post mentions |

The tables in `../output/social_ukr_2022/` (`R/17_social_pilot.R`) join these to the model's answers and add the photo checks: whether each photo, as the preview serves it, carries camera (EXIF), editing (XMP, IPTC) or content-credential (C2PA) metadata.

## Attacks found by the model and their SHCC match

`llm_events_ukr_2022.csv`, `llm_events_syr_2023.csv`, `llm_events_ukr_2025.csv` and `llm_events_syr_2025.csv` (`R/11_match_shcc.R ukr`, `syr`, `ukr 2025`, `syr 2025`): the attacks the model's incidents describe with a first-level area and a date in the pilot year, after the same attack in several reports is counted once. Ukraine: 59 attacks between 24 February and 31 December 2022, all dated to the day (README, result 4). Syria: 12 attacks in 2023, 7 dated to the day and 5 to the month only (result 6). For 2025 (result 9): Ukraine, 33 attacks, 28 dated to the day and 5 to the month only; Syria, 12 attacks, 4 dated to the day and 8 to the month only. An attack's details combine its reports: a yes/no detail is yes if any report says so, a category is the value most reports give, and the numbers killed and injured are shown as the range across reports.

| Column | Meaning |
|---|---|
| `level` | `day` for attacks dated to the day; `month` for attacks dated only to the month |
| `event_id` | Row number |
| `date`, `month`, `area`, `settlement` | Date (or month), first-level area (in Ukraine, Kyiv city and Kyiv Oblast are one area) and town of the attack |
| `facility`, `facility_type`, `targets`, `facility_harm`, `weapon`, `perpetrator`, `perpetrator_name` | As coded by the model (extraction codebook v2) |
| `force` | The force named, in one spelling (for example "Russian forces") |
| `any_death`, `killed`, `injured` | Whether a report says anyone was killed; all people killed and injured (health workers, patients and others), as the range across reports |
| `hw_killed` to `others_injured`, `transport_n` | The largest number any report gives |
| `intent_as_reported`, `intent_reports` | What the reports say about intent: the most common value, and the number of reports giving each |
| `intent_signs` | Every sign of intent that any report states |
| `service_impact`, `days_out_of_service` | What happened to care, as reported |
| `any_reported` | At least one report states the attack as fact, not only as an allegation |
| `summary` | The model's one-sentence summary |
| `n_reports`, `n_reports_ii` | Reports that describe the attack; of these, reports from Insecurity Insight itself |
| `other_source` | At least one report came from an organisation other than Insecurity Insight |
| `first_report`, `first_report_other` | Date of the first ReliefWeb report of the attack; of the first from another organisation |
| `days_to_report` | Days from the attack to its first ReliefWeb report |
| `first_rw_id`, `first_source`, `first_url` | That first report |
| `shcc_status` | Matched in the same area within a day (for `month` rows, in the same month). Ukraine: `matched` (51), `likely repeat of a matched attack` (2), `possibly in SHCC (no area)` (4), `not found in SHCC` (2). Syria: `matched` (3 by day, 5 by month), `not found in SHCC` (4 dated to the day) |
| `sind_id`, `possible_sind_id` | The SHCC incident (SiND Event ID) matched, or possibly matched |
| `days_report_to_entry` | Days from the first ReliefWeb report to the day SHCC entered the matched incident |
| `days_report_to_published` | Days from the first ReliefWeb report to the first HDX release that held the matched incident |

## SHCC entry dates

`shcc_<iso3>_<year>_incidents.csv` (`R/08_shcc_versions.R`): one row per incident of the pilot year in the current SHCC file, with its SiND Event ID, the date of the attack, the date Insecurity Insight entered it, the days between, the first-level area and the first HDX release that held it. These rows come from the SHCC files, so, like them, they are not in the repository; `08` writes them when the commands in the main README are run, before `11`, `12` and `13` read them.
