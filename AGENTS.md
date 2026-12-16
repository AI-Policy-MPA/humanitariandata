# Instructions for a coding agent in this repository

Read `README.md` first: it states the policy question, audience, data, alternatives, criteria, results, and how to reproduce them. This file adds the decisions needed to work here without guessing.

## The project

- Individual project, MPA 2479 Applied AI for Public Policy (Brown, fall 2026). Owner: Shwetha Mangalesh.
- Audience: UN OCHA, in particular its Centre for Humanitarian Data, which runs the Humanitarian Data Exchange (HDX). WHO SSA and SHCC are data sources, not the audience.
- The problem is that attacks on health care are recorded late and incompletely. A language model is one alternative being tested (Alternative E), never the problem itself.
- Pilots, set up in `project/R/countries.R`: Ukraine 2022 and 2025 and Syria 2023 and 2025 (model run and match with SHCC), and the occupied Palestinian territory 2023 (release history of the SHCC record only). The 20 hand-coded reports are from Ukraine 2022.

## Data and definitions

| Item | Decision |
|---|---|
| Period | ReliefWeb reports dated 1 Jan 2022 to the download date: 28 Oct 2026 for Ukraine, 2 Dec 2026 for Syria. Pilot years: 24 Feb to 31 Dec 2022 and 2025 for Ukraine, 2023 and 2025 for Syria, 2023 for oPt |
| Text source | ReliefWeb reports whose primary country is the pilot country, by the report's own date (`date_original`), through ReliefWeb API v2. Ukraine: 11,062 reports; Syria: 6,919 |
| Reports coded | `year` is the pilot year and `english`, `words_50` and `health_mention` are all TRUE in `project/data/processed/reliefweb_<iso3>_2022_2026_reports.csv`: 1,583 for Ukraine 2022, 663 for Syria 2023, 408 for Ukraine 2025, 368 for Syria 2025 |
| Coded record | Insecurity Insight's SHCC data for each country on HDX (CC BY-SA). HDX replaces the current files with each update and keeps no earlier copies; the results use the versions updated on 7 Dec 2026 (Ukraine), 23 Nov 2026 (Syria) and 30 Nov 2026 (oPt), kept in `project/data/raw/hdx_<iso3>/`. The earlier releases compared are listed in `countries.R` |
| Unit, stage 2 | One report. `attack_hc`: does the report describe at least one specific attack on health care? `yes` / `no` (`project/docs/codebook_screen_v1.md`) |
| Unit, stage 3 | One incident: one attack at one place on one date (`project/docs/codebook_extract_v2.md`, one codebook for every country) |
| Attack (event) | Model incidents with the same date, area and settlement are one attack. Its details combine its reports: yes if any report says yes, the most common category, numbers killed and injured as a range across reports |
| Matching to SHCC | `project/R/11_match_shcc.R`. Same first-level area (SHCC gives no place below it) and date within ±1 day (0, 3 and 7 days as checks); attacks dated only to the month are matched by month. Each SHCC incident is used once, closest dates first. Area spellings are made uniform by the `admin1` function of each country in `countries.R`; in Ukraine, Kyiv city and Kyiv Oblast are one area. Probability of matching by coincidence: the same matching with the dates moved 7, 14, 21 and 28 days either way |
| Model runs | `project/data/processed/llm_runs/extract_ukr_2022_20261202_222807_*`, `extract_syr_2023_20261202_222853_*`, `extract_ukr_2025_20261216_135541_*` and `extract_syr_2025_20261216_135547_*` (`claude-opus-5-5`, effort medium, Batch API; the same prompt and codebooks). `11` uses the run named by `run=`, or else the latest run for the pilot and year |
| SHCC incident identity | `SiND Event ID`. IDs change between releases for some incidents |
| Social media pilot | 50 posts drawn at random (seed 20221231) from the 2022 posts of six official Ukrainian Telegram channels that mention a hospital or health facility, an ambulance or medics (`project/R/15_telegram_pull.R`); coded with the Ukraine prompt and schema unchanged (`16_code_posts_llm.R`); summarised in `17_social_pilot.R` |

## How to run

- R only (version 4.3 or later), tidyverse style, with comments.
- Run every script from the `project/` folder: `cd project`, then `Rscript R/<script>.R`. Scripts are numbered in run order (there is no `01` or `04`). `03`, `07`, `08` and `11` take the pilot as an argument (`ukr`, `syr`, `pse`; `11` only `ukr` and `syr`). `08`, `09` and `11` also take a year (`ukr 2025`); without one they use the pilot's first year.
- To reproduce the website and tables, run the commands in the README section "Reproducibility". They need internet access and no keys. If HDX answers with a firewall challenge, `03` and `07` wait and retry, then stop; run them again later. Do not work around the challenge.
- `countries.R` and `hdx_helpers.R` are sourced by other scripts; they are not steps of their own.
- `docs/index.html` and `docs/toolkit.html` are written by `project/R/12_build_site.R` and `13_build_toolkit.R` from `project/R/templates/`. Edit the templates or scripts and rebuild; do not edit the pages by hand.
- The website reads the policy question, problem statement, alternatives, criteria, projected outcomes and the "Limits" paragraph from `README.md`. Change them there, then rebuild.
- `relay/worker.js` passes on only requests that carry the published prompt and output schema, checked by their SHA-256 hashes (`PROMPT_SHA256`, `SCHEMA_SHA256`). If `docs/data/prompt.txt` or `docs/data/schema.json` change, update the hashes, or the relay refuses every reading call. The page uses the relay only when the `data-relay` address on the card maker's form in `project/R/templates/toolkit.html` is set. Never put an API key in the relay's files or the page.
- The live map is updated every day by `.github/workflows/live-map.yml`, which runs `project/R/18_live_pull.R`, `19_live_code.R` and `20_live_build.R` and commits `project/data/processed/live/` and `docs/data/live/`. Pull before pushing. Article and report text stays in `project/data/raw/live/` (not pushed); only titles, links, outlet names, codes and cards are committed. News pages are read only through Anthropic's web fetch tool; a site that refuses is counted, never fetched another way. The job's key and ReliefWeb app name are repository secrets (`ANTHROPIC_API_KEY`, `RELIEFWEB_APPNAME`), and each run stops at its `--max-usd` limit.

## Do not change

- The Problem Statement, Why UN OCHA and Use of AI sections of `README.md`: they are in the owner's own words.
- The codebooks in `project/docs/`: they are sent verbatim to the model and their checksums are recorded in each run's `_batch.json`. Propose a new version in a new file instead.
- `hand-coding/data/processed/hand_codes_20.xlsx` and any file in an `llm_runs/` folder: these are recorded results.
- Do not run `02_reliefweb_pull.R`, `09_code_reports_llm.R`, `16_code_posts_llm.R` or `hand-coding/R/03_code_llm.R` unless the owner asks: they need the owner's keys, and `09` and `16` cost money.
- `15_telegram_pull.R` reads Telegram's public channel previews one page every 1.5 seconds. Do not shorten the pause or work around a refusal: it stops on any answer other than 200.

## What stays out of the repository

- ReliefWeb report text and Telegram post text, which belong to their sources: store ids, links and codes only. The post text and photos stay in `project/data/raw/telegram/`.
- The earlier SHCC releases and the oblast outlines, downloaded into `project/data/raw/` (not pushed). The three current SHCC files the results use are the exception: they are kept in `project/data/raw/hdx_<iso3>/` because HDX replaces them in place. Do not replace them unless the owner asks; if a newer file is downloaded with `03`, rerun `08` and `11` before `12` and `13`.
- Anything in an `output/local/` folder: working sheets that hold report text or SHCC event descriptions.
- API keys (`RELIEFWEB_APPNAME`, `ANTHROPIC_API_KEY`, kept in `~/.Renviron`).

Never invent data, figures or citations; say when something cannot be verified.
