# Surveillance of Attacks on Health Care

Applied AI for Public Policy, Fall 2026 (Prof. Han Zhang).
Shwetha Mangalesh

**Website:** <https://ai-policy-mpa.github.io/humanitariandata/> (analysis page) and <https://ai-policy-mpa.github.io/humanitariandata/toolkit.html> (Pilot OCHA toolkit), built from this repository by `project/R/12_build_site.R` and `project/R/13_build_toolkit.R`

## Summary

| | |
|---|---|
| **Policy question** | How can the UN Office for the Coordination of Humanitarian Affairs (OCHA) obtain complete and current data on attacks on health care to guide humanitarian response decisions? |
| **Audience** | UN OCHA, in particular its Centre for Humanitarian Data |
| **Data** | Original reports posted on ReliefWeb, OCHA's own information service, read and coded with a language model; compared with the coded incident records of the Safeguarding Health in Conflict Coalition (SHCC) and the WHO Surveillance System for Attacks on Health Care (SSA) |
| **Pilots** | Ukraine, 2022 and 2025; Syria, 2023 and 2025; and the occupied Palestinian territory (oPt), 2023, for the release history of the SHCC record only |
| **Method** | Bardach and Patashnik's eightfold path; the analysis page takes the eight steps in order |
| **End Goal** | A web page for OCHA with a toolkit (a live map, a card maker and a guide to the cards), and this repository with open-source code, and data where licenses allow, to re-run the analysis and simulations |

## The website and the toolkit

**[Analysis page](https://ai-policy-mpa.github.io/humanitariandata/)** (`docs/index.html`). The eight steps in order. The evidence is in five findings: (1) how the published SHCC record of Ukraine's 2022 attacks changed with each release; (2) a screening test on 20 reports coded by hand; (3) a model run on the 2025 ReliefWeb reports on Ukraine, matched to the SHCC record, with maps by oblast, counts by month and the delays from attack to report to entry; (4) the same checks in Syria (2023 and 2025) and the occupied Palestinian territory (2023); and (5) what changed between 2022 and 2025. The page then sets out the alternatives, criteria, projected outcomes, trade-offs, decision, key message, limits and use of AI, and how to rebuild it or run the method for another country.

**[Pilot OCHA toolkit](https://ai-policy-mpa.github.io/humanitariandata/toolkit.html)** (`docs/toolkit.html`). The method put to work, in three views:

- **Live map.** Every morning a scheduled job reads the new ReliefWeb reports and the news from the outlets' feeds in `project/data/live_sources.csv` and GDELT's news index, and maps each attack on health care the model finds, at its first-level area. An attack reported by several outlets is shown once, with every outlet; one that only one outlet reports is marked "single source". Filters: period, country, stated intent, and attacks reported by two or more outlets. Each daily run stops at $3. Read from published reports, the map is retrospective: it shows attacks once they are reported, not as they happen.
- **Card maker.** A report, a link or a document goes in; one incident card per attack comes out, with the pilot's prompt and output schema. Visitors without an Anthropic API key use the project's relay (below), so the tool works for anyone until the relay's monthly spending limit is reached.
- **Reading a card.** What each field means, with cards from the 2025 Ukraine and Syria runs.

A disclaimer on the toolkit says the cards are unverified, that intent is as reported, that outlets differ in reliability and affiliation, and that the model misses attacks.

The README follows the eightfold path: step 1, [Problem Statement](#problem-statement) and [Why UN OCHA](#why-un-ocha); step 2, [Data Sources](#data-sources-and-evidence), [Analysis Plan](#analysis-plan) and [Results](#results); step 3, [Alternatives](#alternatives); step 4, [Criteria](#criteria); step 5, [Projected Outcomes](#projected-outcomes); step 6, [Weighing the alternatives](#weighing-the-alternatives); step 7, [Decision](#decision); step 8, [Key message](#key-message).

## Problem Statement

Attacks on health care are increasing faster than the surveillance systems can record them. Across 36 countries affected by conflict, the Safeguarding Health in Conflict Coalition recorded 3,623 incidents of violence against or obstruction of health care in 2024, an average of nearly ten per day and a 62% increase since 2022. More than 900 health workers were killed. Each incident report is still read and coded manually by analysts at a small number of surveillance organizations, and the volume of reports now exceeds their capacity to process them. As a result, incidents enter the record with delay or not at all, and the data used to direct the humanitarian medical response and to support accountability are incomplete and out of date at the point of use.

Source: Safeguarding Health in Conflict Coalition and Insecurity Insight (2025), [*Epidemic of violence: Violence against health care in conflict 2024*](https://www.insecurityinsight.org/wp-content/uploads/2025/04/2024-SHCC-Annual-Report.pdf).

## Why UN OCHA

OCHA coordinates the humanitarian response that these data are meant to inform. Its Centre for Humanitarian Data runs the [Humanitarian Data Exchange](https://data.humdata.org/), where the SHCC incident data are published. OCHA does not collect these data. It depends on SHCC, WHO, and others to record attacks, and it uses what they record to make decisions. OCHA also runs [ReliefWeb](https://reliefweb.int), which collects reports from humanitarian agencies, UN missions, NGOs and news outlets. This gives OCHA direct access to report text that can be screened for attacks on health care.

## Data Sources and Evidence

| Source | What it contains | Utility |
|---|---|---|
| [ReliefWeb](https://reliefweb.int) (OCHA) | Full text of situation reports, flash updates, agency statements and news reports, searchable by country and date. All reports are downloaded through the [ReliefWeb API](https://apidoc.reliefweb.int/) (version 2), which needs an approved app name; the public RSS feed returns only the most recent reports. | Main text source: the reports the model reads and codes |
| [Insecurity Insight, SHCC attacks on health care data](https://data.humdata.org/dataset/shcchealthcare-dataset) | Incident records of attacks on health care in conflict-affected countries, coded by analysts, with the date each incident was entered | Comparison: which incidents found in the reports are already in the coded record, and how long after the report they were entered |
| Insecurity Insight country data on HDX: [Ukraine](https://data.humdata.org/dataset/ukraine-data-on-attacks-on-aid-operations-education-health-and-protection), [Syria](https://data.humdata.org/dataset/syria-violent-and-threatening-incidents-against-healthcare), [occupied Palestinian territory](https://data.humdata.org/dataset/opt-violent-and-threatening-incidents-against-healthcare) | The same incident records: the current file and each earlier release covering the pilot year (listed in `project/R/countries.R`) | Comparison: how the published record changed after the year ended |
| WHO SSA [dashboard](https://extranet.who.int/ssa/) and [methodology](https://www.who.int/publications/i/item/surveillance-system-for-attacks-on-health-care-(-ssa)) | Attacks recorded and verified by WHO | Second comparison, at the level of counts. WHO's running totals for Ukraine are taken from the ReliefWeb reports that quoted them at the time |
| [Aid Worker Security Database](https://humanitarianoutcomes.org/AWSD-codebook) | Major incidents of violence against aid workers | Cross-check for incidents involving health workers |

ACLED is not used. Its licence (section 7.1) bars using ACLED content to test AI systems without written permission.

**Why original reports.** In an earlier test I had a model code the perpetrator of 48 incidents in the SHCC Colombia file for 2022 to 2024, using the "Event Description" field. The model matched the analysts in 38 of 48 incidents. But those descriptions are the analysts' own short summaries, with details removed before publication, and in two incidents the analysts coded an armed actor where the summary names none. Coding the summaries shows whether a model can copy the analysts. It does not test the step that limits capacity, which is reading the reports themselves. This project therefore codes the reports.

**The sources record different attacks.** Parada and colleagues compared WHO's records of attacks on health care in 2017 with Insecurity Insight's Security in Numbers Database. Of 254 unique events, only 33 appeared in both datasets (the authors report 12.9%; 33 of 254 is 13.0%), and 22 of 31 countries had no overlap at all. The authors conclude that the minimal overlap suggests significant under-reporting of attacks on health care. 

> Parada, V., Fast, L., Briody, C., Wille, C., & Coninx, R. (2023). Underestimating attacks: Comparing two sources of publicly-available data about attacks on health care in 2017. *Conflict and Health, 17*, Article 3. https://doi.org/10.1186/s13031-023-00498-w

**Language models can code text as accurately as expert coders on some tasks.** Törnberg tested GPT-4 on identifying the political affiliation of politicians from single posts on X (Twitter) across 11 countries. GPT-4 was more accurate than expert coders, crowd workers, and supervised classifiers in every country studied. The task is different from coding incident reports of attacks on health care, which is what this project tests. 

> Törnberg, P. (2025). Large language models outperform expert coders and supervised classifiers at annotating political social media messages. *Social Science Computer Review, 43*(6), 1181–1195. https://doi.org/10.1177/08944393241286471

## Alternatives

Each alternative is an action OCHA could potentially take. Alternative A is the baseline against which the others are compared.

| | Alternative | Action Item | Addresses |
|---|---|---|---|
| A | Let present trends continue | No change. OCHA continues to use SHCC and WHO SSA data as each organization publishes them. | Baseline |
| B | More analysts | OCHA funds, or mobilizes donor funding for, additional coding staff at Insecurity Insight (SHCC) and WHO SSA. | Timeliness |
| C | Two-speed release | OCHA sets a standard on HDX for publishing a short core record of each incident (date, location, type of attack) soon after it is reported, with the full coding released later. | Timeliness |
| D | Pool the sources | OCHA convenes SHCC, WHO SSA, ACLED, and the Aid Worker Security Database to adopt a shared codebook and publish one merged, de-duplicated dataset on HDX. | Completeness |
| E | AI-assisted coding, towards live reporting | Insecurity Insight already uses AI tools to find incidents in open sources. OCHA's Centre for Humanitarian Data adds a shared tool in which a language model screens OCHA's own ReliefWeb reports and the news for attacks on health care and drafts the codes for each incident, including what each report says about intent and the signs of it, which the public record does not hold, and analysts review and correct them. Reading published reports is retrospective, so the cards analysts check become the data to train a secure model through which health workers on the ground report attacks and get protection guidance as they happen. | Timeliness, Completeness |

## Criteria

Each alternative is judged on the criteria below. Completeness, timeliness and accuracy are the measures of the Analysis Plan; cost comes from the hand-coding test, and equity from a review of who the coding could miss.

| Criterion | Question | Measure | Evidence |
|---|---|---|---|
| Completeness | Does the record include the attacks described in OCHA's own reports? | Share of incidents found in ReliefWeb reports that are not in the SHCC record | Ukraine 2022: 51 of the 59 attacks found match an SHCC incident (same oblast, ±1 day), against a 43% probability of matching by coincidence, and they cover 7% of the SHCC incidents that give an oblast. Syria 2023: 9 of 12 match in the same month (36% probability of matching by coincidence) (results 4 and 6). Ukraine 2025: 25 of 28 match (44% probability of matching by coincidence), covering 5%; Syria 2025: 7 of 11 in the same month (15% probability of matching by coincidence) (result 9) |
| Timeliness | How soon after an attack is it in the record OCHA can use? | Days from the incident, or from the first ReliefWeb report, to entry in the SHCC record; growth of the published count after its first release | Entered by the end of the year: Ukraine 2022, 59%; Syria 2023, 79%; oPt 2023, 55%. Matched Ukraine attacks reached the first public release a median of 345 days after their first ReliefWeb report (results 1 and 5). Entered by the end of the year, 2025: Ukraine 88%, a median of 27 days from attack to entry (189 for 2022); Syria 93% (result 9) |
| Accuracy | Are the codes right? | Agreement with hand codes (recall and precision for `yes`); for incident details, agreement with SHCC's coding of the same attacks, against the probability of agreeing by coincidence | Screening, 20 hand-coded reports: recall 0.25, precision 1.00. Details: health workers killed in 6 of the 9 matched attacks where SHCC records it (29% probability of agreeing by coincidence); damage agrees no more often than by coincidence (results 3 and 7) |
| Cost | What does coding cost? | Model cost per 1,000 reports; analyst time | $17.55 per 1,000 reports (hand-coding test, standard prices); about $7 per 1,000 with the Batch API: $11.45 for 1,583 Ukraine reports and $3.99 for 663 Syria reports; for 2025, $2.82 for 408 Ukraine reports and $2.36 for 368 Syria reports |
| Equity | Are some places missed more than others? | Model miss rate and record gaps in front-line and occupied areas, against the rest | Not measured in the pilots |

## Analysis Plan

The analysis follows the staged coding approach used in class. Each stage has its own codebook, and each is audited before the next one runs.

| Stage | Question | Codebook | What was done |
|---|---|---|---|
| 1. Collect | All ReliefWeb reports on the pilot country, 2022 to 2026 (`project/R/02_reliefweb_pull.R`, `05_reliefweb_combine.R`) | n/a | Ukraine: 11,062 reports (as of 28 Oct 2026). Syria: 6,919 (as of 2 Dec 2026) |
| 2. Screen | Does the report describe at least one attack on health care? (yes / no) | SHCC event criteria, *Attacks Data Codebook* (2019): `project/docs/codebook_screen_v1.md` | Run on the English reports that mention health care (`project/R/09_code_reports_llm.R`): Ukraine 2022, 122 of 1,583 coded yes; Syria 2023, 25 of 663; Ukraine 2025, 56 of 408; Syria 2025, 35 of 368 |
| 3. Extract | For each incident in a "yes" report: date, place, what was hit, who was harmed, weapon, perpetrator, intent as reported and signs of intent, and the effect on care | One codebook for every country, following the SHCC columns: `project/docs/codebook_extract_v2.md` | Run with stage 2: Ukraine 2022, 176 incidents (94 dated to the day); Syria 2023, 39 (8 dated to the day); Ukraine 2025, 79 (51); Syria 2025, 43 (9) |
| 4. Match | Is each incident already in the SHCC record, when was it entered, and are its details coded as SHCC codes them? | Same date and first-level area (the public SHCC file gives no place below it), with the probability of matching by coincidence; then detail by detail | Done for Ukraine 2022 and 2025 and Syria 2023 and 2025 (`project/R/11_match_shcc.R`); every SHCC release kept for Ukraine 2022 and 2025, Syria 2023 and 2025 and oPt 2023 compared (`project/R/08_shcc_versions.R`) |
| 5. Audit | Check the model's codes against people | Same codebooks | Screening: the 20 reports coded by hand. Extraction: SHCC's analysts' coding of the same attacks (stage 4) |

What this tells OCHA:

- **Completeness:** the share of incidents described in OCHA's own reports that are missing from the coded record (Alternatives A and D).
- **Timeliness:** the number of days between a report appearing on ReliefWeb and the incident being entered in the SHCC record (Alternatives B and C).
- **Model performance:** how often the model's screening misses an attack or flags a report that has none, and how often its codes agree with mine. This is the projected outcome for Alternative E.

ReliefWeb content belongs to its original sources, so this repository stores report links, identifiers and codes, not the full report text.

## Results

Figures and tables are on the website; each result names the file it comes from, in `project/output/` (one folder per pilot: `ukr_2022/`, `ukr_2025/`, `syr_2023/`, `syr_2025/`, `pse_2023/`) or `project/data/processed/`. Model results are from the runs of 2 Dec 2026 (Ukraine 2022, Syria 2023) and 16 Dec 2026 (Ukraine and Syria 2025).

**1. The published record arrives late and keeps changing.** Incidents of the pilot year in the first HDX release and now, and how many were entered by the end of that year:

| Pilot | First release | Incidents then | Incidents in the current file | Entered by 31 Dec of the year | Median days, attack to entry |
|---|---|---|---|---|---|
| Ukraine 2022 | v. 21 Feb 2023 | 707 | 981 | 59% | 189 |
| Syria 2023 | v. May 2024 | 41 | 48 | 79% | 22.5 |
| oPt 2023 | v. May 2024 | 761 | 1,191 | 55% | 20 |
| Ukraine 2025 | v. May 2026 | 613 | 563 | 88% | 27 |
| Syria 2025 | none kept | | 57 | 93% | 34 |

For Ukraine the count rose with each release (781 in May 2023, 937 in May 2025) except May 2026 (921), and 619 of today's 981 were in the first release. Entries arrive in batches, so part of the delay may be back-filling. Syria's May 2025 release held 61 incidents for 2023, 16 of which are no longer in the current file. In oPt, 798 of the 1,191 incidents are in the Gaza Strip, 787 of them from 7 October. For 2025, the May 2026 release held 613 Ukraine incidents dated 2025; the current file holds 563, of which 541 were in that release. No earlier release of Syria's 2025 incidents was kept, and HDX now replaces the file with each update and keeps no earlier copies, so for 2025 the day each incident first became public cannot be measured. Source: `shcc_versions.csv`, `shcc_entry_timing.csv`, `shcc_first_release.csv` in each pilot folder.

**2. ReliefWeb carried running totals at the time.** 93 reports dated 24 Feb 2022 to 28 Feb 2023 quote a total of attacks on health care in Ukraine, most of them WHO's count of verified attacks: 72 in March 2022, 323 in June and 715 in December. The totals were found with a fixed text pattern. In the reports both methods read, the model recorded a WHO total in all 57 where the pattern found one (the same number in 52) and in 67 more that the pattern missed. Source: `project/data/processed/reliefweb_quoted_totals.csv`, `project/output/ukr_2022/llm_totals_check.csv`.

**3. In the screening test the model and the hand codes disagreed on what counts.** On the 20 reports coded by hand, the model agreed in 17 (accuracy 0.85; always answering no scores 0.80), with recall 0.25 and precision 1.00. All three disagreements are reports that describe attacks only in general terms or as totals, which rule B2 codes `no`. The full run gave the same codes for the 20. Source: `hand-coding/README.md`, `project/output/ukr_2022/llm_hand_code_check.csv`.

**4. In Ukraine in 2022, most attacks the reports describe are already in the SHCC record.** The model read the 1,583 English 2022 reports that mention health care and coded 122 `yes`; they list 176 incidents. After removing repeats (the Mariupol maternity hospital strike of 9 March is in 19 reports), 59 attacks have a date and an oblast. Each is matched to an SHCC incident in the same oblast within a set number of days, closest dates first, each SHCC incident used once. The public SHCC file gives only the date and oblast of each incident, so a match shows that two records fall in the same oblast on nearby dates, not that they are the same attack. To measure the probability of matching by coincidence, the matching is run eight more times with every attack moved 7, 14, 21 or 28 days earlier or later. A moved attack keeps its oblast and season but is too far from its own incident to match it, so whatever it matches is a different attack: its match rate is the probability of matching by coincidence, which depends only on how busy each oblast was (in Donetsk and Kharkiv, about half within ±1 day).

| Dates within | Attacks matched | Share | Probability by coincidence |
|---|---|---|---|
| The same day | 44 of 59 | 75% | 22% |
| ±1 day | 51 of 59 | 86% | 43% |
| ±3 days | 56 of 59 | 95% | 57% |
| ±7 days | 58 of 59 | 98% | 76% |

±1 day is the main result; within ±7 days a date moved by 7 days can reach its own incident, so the probability of matching by coincidence in that row is too high. Part of the match is circular: the 21 attacks that reached ReliefWeb only through Insecurity Insight's own updates all match; of the other 38, 30 match (79%, against a 44% probability of matching by coincidence). Of the 8 not matched, 2 repeat a matched attack, 4 fall within a day of an SHCC incident with no oblast, and 2 have no SHCC incident nearby (a pharmaceutical warehouse in Mykolaiv, 17 Oct 2022, and a second spelling of the matched Vilniansk maternity hospital strike). The 59 cover 51 of the 721 SHCC incidents from 24 Feb 2022 that give an oblast (7%). Source: `project/output/ukr_2022/llm_match.csv`, `llm_by_source.csv`, `project/data/processed/llm_events_ukr_2022.csv`.

**5. ReliefWeb carried attacks within a week; the first public release came about a year later.** The first ReliefWeb report came a median of 7 days after the attack. For the 51 matched attacks, Insecurity Insight entered the incident a median of 27 days after that report, and the first HDX release that held it came a median of 345 days after it. Source: `project/output/ukr_2022/llm_timeliness.csv`.

**6. In Syria the reports date few attacks to the day.** The model read the 663 English 2023 reports on Syria that mention health care and coded 25 `yes`, with 39 incidents, only 8 dated to the day; most come from monthly summaries. After removing repeats, 12 attacks have a governorate (7 dated to the day, 5 to the month). By day, 3 of the 7 match (12% probability of matching by coincidence); by month, 9 of the 12 (75%, against 36%). The probability of matching by coincidence is measured as in result 4; for the match by month, the dates are moved 1, 2 and 3 months earlier and later. The 9 cover 20% of the 46 SHCC incidents of 2023 that give a governorate. Source: `project/output/syr_2023/llm_funnel.csv`, `llm_match.csv`, `project/data/processed/llm_events_syr_2023.csv`.

**7. Who was harmed is picked up well above coincidence; damage is not.** For the 51 matched Ukraine attacks, each detail is set beside the SHCC column for the same thing. Some details are common enough that two different attacks often share them. So the agreement is compared with the probability of agreeing by coincidence, measured as in result 4: the pairs formed when the dates are moved 1 to 4 weeks are different attacks in the same oblast, and how often they share a detail is what base rates alone give. For example, where SHCC places an attack at a health building, the model's attack in a moved-date pair is also at one 67% of the time. Where SHCC records the detail, the model's reports also show it for:

| Detail (SHCC column) | Model also | Probability by coincidence |
|---|---|---|
| Health workers killed | 6 of 9 (67%) | 29% |
| Health workers injured | 4 of 8 (50%) | 22% |
| Attacks on emergency medical services | 5 of 11 (45%) | 8% |
| Children's or women's health services | 7 of 15 (47%) | 27% |
| At a health building (Location of Incident) | 29 of 37 (78%) | 67% |
| Facility damaged or destroyed | 23 of 37 (62%) | 62% |
| Facility destroyed | 0 of 5 | 6% |

The weapon group agrees in 39 of 43 attacks (91%, against a 72% probability of agreeing by coincidence). The perpetrator agrees whenever both name one, but so do the moved-date pairs, since almost all attacks in Ukraine are attributed to a state force. Syria has too few matches to compare. Source: `project/output/ukr_2022/llm_fields.csv`.

**8. The reports hold details responders need that the public record does not.** Of the 59 Ukraine attacks, the reports state whether anyone was killed for 29 (someone was, in 24), at least one sign used to judge intent for 29 (the facility itself struck, 27; struck before, 4; a second strike on responders, 1; a marked or notified facility, 1), and what happened to care for 7. Of the 12 Syria attacks, 3 state deaths and 5 a sign of intent. In 2025, the reports state at least one sign of intent for 16 of the 33 Ukraine attacks (28 dated to the day, 5 to the month only), and intent itself for 4. The public SHCC file holds none of these. Source: `project/output/ukr_2022/llm_response.csv`, `llm_forces.csv`, and the same files for `syr_2023/` and `ukr_2025/`.

**9. Between 2022 and 2025, SHCC entry became much faster.** The same checks, with the same model, prompt and codebooks, on Ukraine in 2022 and 2025:

| | Ukraine 2022 | Ukraine 2025 |
|---|---|---|
| Incidents of the year in the current SHCC file | 981 | 563 |
| Incidents of the year in the first release kept | 707 (v. 21 Feb 2023) | 613 (v. May 2026) |
| Entered by 31 December of the year | 59% | 88% |
| Median days from attack to entry | 189 | 27 |
| English ReliefWeb reports that mention health care | 1,583 | 408 |
| Reports coded as describing a specific attack | 122 | 56 |
| Attacks dated to the day, with an oblast, after removing repeats | 59 | 28 |
| Matched to an SHCC incident within ±1 day (probability of matching by coincidence) | 86% (43%) | 89% (44%) |
| SHCC incidents with an oblast that the model's attacks cover | 7% | 5% |
| Median days from attack to the first ReliefWeb report | 7 | 20.5 |
| Median days from the first report to SHCC entry (matched attacks) | 27 | 19 |
| Median days from the first report to the first HDX release (matched attacks) | 345 | cannot be measured |
| Model cost per 1,000 reports (batch prices) | $7.23 | $6.91 |

In 2025 none of the 28 attacks reached ReliefWeb only through Insecurity Insight's own updates, so none of the matches is circular in that way. In Syria, 93% of the 2025 incidents were entered by 31 December, against 79% for 2023, and the median from attack to entry was 34 days, against 22.5. The model read the 368 English 2025 reports on Syria that mention health care and coded 35 `yes`, with 43 incidents, 9 dated to the day; of the 12 attacks with a governorate (11 once attacks in the same place and month are joined), 7 match by month (64%, against a 15% probability of matching by coincidence), and they cover 12% of the 57 SHCC incidents of 2025. Source: `project/output/ukr_2025/`, `project/output/syr_2025/`, `project/data/processed/llm_events_ukr_2025.csv`, `llm_events_syr_2025.csv`.

**A small pilot on social media data.** Based on feedback during my presentation, I ran a small pilot on Telegram, where Ukrainian authorities and aid groups also report attacks. The same model, prompt and codebooks read 50 posts of 2022 from six official channels ($0.38). It coded 6 as describing a specific attack; 4 of the 5 with a date and an oblast match an SHCC incident within a day (against a 57% probability of matching by coincidence). All 6 give the date to the day and name the force, but none states the effect on care, and none of the 56 photos, as Telegram serves them, carries camera or content-credential metadata. Six posts are too few to compare with ReliefWeb, so the pilot is not used in the results or on the website. Social media data needs a deep dive: more posts, other platforms and unofficial channels, and a reader of Ukrainian to check the cards. Source: `project/output/social_ukr_2022/`.

**Limits.** Whether each match is the same attack: the public SHCC file gives no place below the first-level area and no description, so some pairs are coincidences; moving the dates measures how many. Repeats are flagged only where reports spell the town the same way: of the 2 Ukraine 2022 attacks with no SHCC incident nearby, one (Vilnyansk, 22 Nov 2022) is probably the matched Vilniansk maternity hospital strike under another spelling, which would leave one, the Mykolaiv warehouse. The figures keep the matching as run. Whether incidents without a day (77 of the 171 in Ukraine 2022, 28 of the 79 in 2025) or described only in attached PDFs or in other languages would change the picture, how the method does in years other than 2022 and 2025 and in oPt, and the equity criterion.

## Projected Outcomes

Each alternative is projected on each criterion from the results above. Cells marked *projection* are judgments drawn from those results; *not measured* marks what the pilots did not test.

| Alternative | Completeness | Timeliness | Accuracy | Cost | Equity |
|---|---|---|---|---|---|
| **A. Let present trends continue** | Most attacks found in ReliefWeb are already in the record: 51 of 59 in Ukraine (43% probability of matching by coincidence) and 9 of 12 in Syria (36% probability of matching by coincidence); 2 Ukraine attacks have no SHCC incident nearby (results 4 and 6). Ukraine 2025: 25 of 28 (44% probability of matching by coincidence) (result 9) | Entered by 31 Dec of the year: Ukraine 59%, Syria 79%, oPt 55%. Matched Ukraine attacks reached the first public release a median of 345 days after their first ReliefWeb report (results 1 and 5). For 2025: Ukraine 88%, Syria 93% (result 9) | Analysts' coding, the reference for the other alternatives | No new cost | Not measured |
| **B. More analysts** | Could add incidents from sources not coded now (*projection*) | Could shorten entry, a median of 189 days from attack to entry in Ukraine 2022 (27 in 2025), but not the time to each release (*projection*) | As A | Staff cost not estimated | Not measured |
| **C. Two-speed release** | No change | Matched Ukraine attacks were entered a median of 27 days after their first ReliefWeb report; a core record released soon after entry could make them public in about a month rather than about a year (*projection*). For 2025 they were entered a median of 19 days after the first report; when they were first published cannot be measured (result 9) | Core fields only (date, first-level area, type of attack), which analysts already code | Low: a release standard on HDX, no new coding (*projection*) | Not measured |
| **D. Pool the sources** | Likely the largest gain: WHO's and Insecurity Insight's records shared 33 of 254 events in 2017 (Parada et al., 2023) (*projection*) | Slower at first, while a shared codebook and de-duplication are agreed (*projection*) | Depends on the shared codebook (not measured) | High: coordination across four organizations (not estimated) | Not measured |
| **E. AI-assisted coding, towards live reporting** | An early signal rather than more coverage: the attacks found in ReliefWeb cover 7% of SHCC's Ukraine 2022 incidents with an oblast and 20% of Syria's 2023 incidents with a governorate (results 4 and 6); 5% of Ukraine's and 12% of Syria's 2025 incidents (result 9) | Reading published reports, it is retrospective: the first ReliefWeb report came a median of 7 days after the attack in 2022 and 20.5 days in 2025, and each pilot year was coded in one batch run (results 5 and 9) | Screening: precision 1.00, recall 0.25 on 20 hand-coded reports. Details: who was harmed well above coincidence; damage no better than coincidence (results 3 and 7) | About $7 per 1,000 reports with the Batch API ($7.23 for Ukraine 2022, $6.91 for Ukraine 2025); analyst review time not measured | Not measured |

## Weighing the alternatives

No alternative does well on every criterion, so the choice depends on what OCHA needs the record for.

| If OCHA's priority is | Best fit | What it gives up |
|---|---|---|
| Getting attacks into the public record sooner, in a way users can check | C. Two-speed release, with every release kept | No change in coverage. For the attacks ReliefWeb carried, the delay in 2022 was mostly in publishing: Insecurity Insight entered the matched Ukraine attacks a median of 27 days after they first appeared in a ReliefWeb report, but they became public on HDX only a median of 345 days after that report. In 2025 entry is fast too, a median of 27 days after the attack, but HDX now replaces the file with each update and keeps no earlier copies, so there is no way to see when an attack first became public. More analysts (B) would speed up entry, which is now fast; their value is in checking live reports from the ground within hours (Decision, item 3). |
| An early signal from OCHA's own reports, with what they say about intent | E. AI-assisted coding, towards live reporting | Completeness. On the 20 reports coded by hand, the model caught 1 of the 4 attacks, and on damage it agreed with SHCC's coding no more often than by coincidence, so analysts must check each draft. Reading published reports, it is retrospective; timely guidance needs reports from the ground (Decision, item 4). |
| Recording more of the attacks that happen | D. Pool the sources | Speed and partner effort. The attacks found in ReliefWeb reports cover 7% of SHCC's Ukraine 2022 incidents that give an oblast (5% in 2025), and 21 of the 59 came only through Insecurity Insight's own updates (none of the 28 in 2025). Pooling would close more of the gap, but asks the most of partners. |

Timeliness carries the most weight here, because in 2022 the delay for the attacks ReliefWeb carried sat in publication, and for 2025 publication cannot be checked; both are steps OCHA can influence. An advocacy report published once a year would weigh completeness more. Equity was not measured for any alternative, and it is the gap the field names most: SHCC says its counts are likely underestimated because of insecurity and communication disruptions ([2025 executive summary](https://insecurityinsight.org/wp-content/uploads/2026/04/2025-SHCC-Executive-Summary.pdf)), and PHR that attacks on hospitals in remote areas often go unreported ([methodology](https://syriamap.phr.org/#/en/methodology)).

## Decision

OCHA should make the release of the record fast and checkable first, then add a model to help analysts read the reports, and use the cards they check to build towards secure, live reporting from the ground.

1. **Now: a two-speed release that users can check (C).** OCHA agrees with Insecurity Insight to post a core record on HDX (date, area and type of attack) soon after each incident is entered; the full coding follows in the regular release. HDX keeps every release, each incident carries the date it was entered and the date it was first published, and incidents removed or changed are logged. Entry has become faster, a median of 27 days from attack to entry for Ukraine in 2025 against 189 for 2022. But because HDX now replaces the file with each update and keeps no earlier copies, no one can check when an incident became public, and the record keeps changing after release: the May 2026 release held 613 Ukraine incidents dated 2025, the current file 563, with no record of why. Analysts already code these fields and HDX can already hold several files in one dataset, so the added cost is small.
2. **In parallel: AI that analysts can use now, as a step towards live reporting (E).** Insecurity Insight already uses AI tools to find incidents in open sources ([2025 SHCC methodology](https://insecurityinsight.org/wp-content/uploads/2026/04/2025-SHCC-Methodology.pdf)), so AI on its own is not new here. What the pilot adds is intent. A model reads OCHA's own ReliefWeb reports and the news and drafts incident cards that record what each report says about intent and the signs it states (such as the facility itself struck, struck before, a second strike on responders, a marked or notified facility, or a precision weapon), along with whether anyone was killed and the effect on care. The reports state at least one sign of intent for 29 of the 59 Ukraine attacks of 2022 and 16 of the 33 of 2025 (28 dated to the day, 5 to the month only). The public SHCC file records none of this: it says where and when attacks happened, not what reports say about whether health care was targeted. The cards record what reports say, not a legal finding. Analysts can start using it now. They check every card, damage and perpetrator are never coded without review, and an attack only one outlet reports is marked as such. ReliefWeb alone is now a thinner and slower source (408 English reports on Ukraine in 2025 against 1,583 in 2022; a median of 20.5 days from attack to first report against 7), so the live map adds news feeds. It costs about $7 per 1,000 reports. Used this way, though, it is retrospective: it tells OCHA what happened days or weeks ago, not what to do now. Its stronger case is timely guidance (item 4), and the cards analysts check now are the data to train it.
3. **Later: more analysts (B) and pooled sources (D).** More analysts would not help by entering attacks faster, which is already fast. They would help with live reporting (item 4): each report from the ground needs an analyst's check before guidance goes out, so analysts must be on call to check reports within hours for the guidance to be timely. D promises the largest gain at the highest cost; Insecurity Insight notes that when collectors do not share data, double counting cannot be checked. D makes more sense once a shared, versioned core record exists.
4. **Next: a secure model for reporting from the ground, with live feedback.** Without it, everything in this analysis stays retrospective. The pilot used a frontier model through a commercial API, on public reports. The next step is a secure model, trained on the cards analysts have checked, that humanitarian organisations run on their own servers, so sensitive reports never leave them. Health workers and partners on the ground would report an attack as it happens (text, photos or voice notes); the model drafts a card, an analyst checks it, and people nearby get live feedback drawn from the checked reports: whether to change a route, warn a facility, or take other protection measures, and the teams that decide on protection and access see it at once. Reports from the ground could also reach attacks the news never covers, the gap the field names most. This timely use is what makes AI worth adopting here, but only under strict guardrails: protection for the people who report and for their locations, an analyst check before any guidance goes out, data-sharing agreements, and a test of whether a smaller model codes as well as the one in the pilot. None of this was tested here.

The pilot cannot yet say whether some places are missed more than others (equity), the gap the field names most; how the method performs in other years, in other languages and on attached PDFs; how the attacks on the live map, read from the news, compare with the SHCC record; or when the 2025 incidents were first published.

## Key message

The record of attacks on health care is mostly complete. In 2022 it was about a year late; by 2025 attacks were entered within weeks, but no one can check when they became public, and the record still changes after release. OCHA can make the release fast and checkable, a model can help analysts read OCHA's own reports now, and a secure model fed by reports from the ground could give timely protection guidance.

Attacks on health care are rising faster than analysts can code the reports. OCHA publishes the record that Insecurity Insight compiles for SHCC on HDX, and that record is meant to guide the medical response, support accountability and inform protection and access decisions.

For Ukraine in 2022, the record was mostly complete: 86% of the attacks a model found in OCHA's own ReliefWeb reports match an SHCC incident, against a 43% probability of matching by coincidence. But it was late. Reports appeared a median of 7 days after an attack, and Insecurity Insight entered the attacks a median of 27 days after the first report, yet they became public on HDX only a median of 345 days after that report. In 2025, 89% of the attacks the model found match an SHCC incident (against a 44% probability of matching by coincidence), and Insecurity Insight entered attacks a median of 27 days after they happened. But HDX now replaces the file with each update and keeps no earlier copies, so there is no way to see when those attacks first became public.

So the first fix is in publishing, not coding: a short core record on HDX soon after entry, with every release kept and every change logged, so users can see what the record held and when. A model can add an early signal and what the public file leaves out, above all what reports say about intent and the signs of it, at about $7 per 1,000 reports, as long as analysts check its work. It misses attacks described only in general terms, and it does not replace the record. Insecurity Insight already uses AI to find incidents, and a model reading published reports is still retrospective. The stronger case is timely: a secure model through which workers on the ground report attacks and get live protection guidance, trained on the cards analysts check now and used only under strict guardrails.

## Reproducibility

The website and every table in `project/output/` rebuild from this repository and public downloads, with no API keys. With R 4.3 or later, install the packages:

```r
install.packages(c("dplyr", "readr", "readxl", "stringr", "tidyr", "purrr", "httr2", "jsonlite"))
```

Then, from the top folder of the repository:

```bash
cd project
for c in ukr syr pse; do Rscript R/07_download_shcc_versions.R $c; Rscript R/08_shcc_versions.R $c; done
Rscript R/08_shcc_versions.R ukr 2025
Rscript R/08_shcc_versions.R syr 2025
Rscript R/06_download_ukraine_boundaries.R
Rscript R/11_match_shcc.R ukr run=20261202_222807
Rscript R/11_match_shcc.R syr run=20261202_222853
Rscript R/11_match_shcc.R ukr 2025 run=20261216_135541
Rscript R/11_match_shcc.R syr 2025 run=20261216_135547
Rscript R/12_build_site.R
Rscript R/13_build_toolkit.R
```

This downloads the earlier SHCC releases from HDX and the oblast outlines, matches the model's saved answers to the SHCC record, and writes both pages to `docs/`. `run=` names the model run the results use (without it, `11` takes the latest run for the pilot and year). The R and package versions that produced the results are in `project/output/session_info.txt` (`R/14_session_info.R`).

**The SHCC files used.** HDX replaces the current SHCC files in place and keeps no earlier copy, so the three the results use are in the repository, in `project/data/raw/hdx_<iso3>/`: the files updated on HDX on 7 Dec 2026 (Ukraine), 23 Nov 2026 (Syria) and 30 Nov 2026 (oPt), each with a `_retrieved.txt` record of its source and download date. The size and MD5 checksum of each are in the `current` row of `project/output/<pilot>/shcc_versions.csv`. To use HDX's newest file instead, run `Rscript R/03_download_shcc.R <pilot>` first: it replaces the file, and the newest counts, entry dates and matches change (on 16 Dec 2026, the Ukraine file held 983 incidents of 2022 rather than 981). `06` and `07` download the oblast outlines and the earlier releases into `project/data/raw/`, which is otherwise not in the repository. If HDX answers with a firewall challenge, `03` and `07` wait and retry, then stop with a message; run them again later.

**Steps that need keys or the report text.** The report text is not in the repository, and these steps' outputs are saved, so they are not needed to rebuild the website. A new run of `09` sends the same prompt and settings, but the temperature cannot be set on this API version, so the model's codes can differ from run to run; the results use the saved runs. The toolkit's replayed answers (`docs/data/replays.json`) are rebuilt by `13` only when the raw answers from `09` are in `project/data/raw/llm_batches/`; otherwise `13` keeps the saved file.

| Script | Needs | Output in the repository |
|---|---|---|
| `project/R/02_reliefweb_pull.R` | A ReliefWeb app name (`RELIEFWEB_APPNAME`); run once per country and year, for example `Rscript R/02_reliefweb_pull.R syr 2023` | None (report text stays in `project/data/raw/`) |
| `project/R/05_reliefweb_combine.R` | The downloads from `02`; for example `Rscript R/05_reliefweb_combine.R syr 2022 2026` | `project/data/processed/reliefweb_<iso3>_2022_2026_reports.csv`, `project/output/reliefweb_<iso3>_2022_2026_summary.csv` |
| `project/R/10_quoted_totals.R` | The report text | `project/data/processed/reliefweb_quoted_totals.csv` |
| `project/R/09_code_reports_llm.R` | The report text and `ANTHROPIC_API_KEY`; costs money (about $7 per 1,000 reports); for example `Rscript R/09_code_reports_llm.R syr 2023 --estimate`, then `--submit` and `--collect --wait`; a year after the country (`ukr 2025`) runs a later year set in `countries.R` | `project/data/processed/llm_runs/`: the model's answer for each report, the incidents and totals, the exact prompt and output schema, and the batch settings |
| `project/R/15_telegram_pull.R` | Internet access to Telegram's public web preview (`t.me/s/`); reads about 1,170 pages, one every 1.5 seconds, and stops on any answer other than 200 (`--plan` only counts the pages) | `project/data/processed/telegram_ukr_2022_channels.csv` and `telegram_ukr_2022_sample.csv`: the channels and the metadata of the 50 posts (no text) |
| `project/R/16_code_posts_llm.R` | The post text from `15` and `ANTHROPIC_API_KEY`; costs money (the 50 posts cost $0.38); `--estimate`, then `--submit` and `--collect --wait` | `project/data/processed/llm_runs/posts_ukr_2022_20261210_124106_*`: cards, stated sources and batch settings |
| `project/R/17_social_pilot.R` | The files from `15` and `16`; downloads the photos of the 50 posts to check their metadata | `project/output/social_ukr_2022/`: the tables of the Telegram pilot (end of Results) |
| `hand-coding/R/01_sample_20.R` to `05_topic_model.R` | The 2022 report text; `03` also needs `ANTHROPIC_API_KEY`; packages `openxlsx`, `tm`, `topicmodels` and `slam` | `hand-coding/data/processed/`, `hand-coding/output/` |

**The live map.** A GitHub Actions job (`.github/workflows/live-map.yml`) runs every day at 05:17 UTC. `R/18_live_pull.R` collects the ReliefWeb reports of the last two days, GDELT's news links and the outlets' feeds; `R/19_live_code.R --run --max-usd 3` screens the headlines and reads each report kept with the pilot's prompt and output schema, stopping at $3; and `R/20_live_build.R` joins the cards that describe the same attack and writes `docs/data/live/incidents.json`. The job needs two repository secrets, `ANTHROPIC_API_KEY` and `RELIEFWEB_APPNAME`. Report text is never committed: only titles, links, outlet names and the cards.

## What is in the repository

| Location | Contents |
|---|---|
| [`LICENSE`](LICENSE) | MIT License for the code; the data keep the terms of their sources (below) |
| [`AGENTS.md`](AGENTS.md), [`CLAUDE.md`](CLAUDE.md) | Instructions for a coding agent working in this repository (`CLAUDE.md` imports `AGENTS.md`) |
| [`TASK.md`](TASK.md) | A task for a collaborator: checking a sample of the totals found in ReliefWeb reports |
| [`docs/`](docs/) | Both web pages, published with GitHub Pages: the analysis page (`index.html`), the Pilot OCHA toolkit (`toolkit.html`) and their photos (`img/`, credited on each page). The toolkit's card maker runs in the browser from `js/` (with the Anthropic TypeScript SDK and its licence in `js/vendor/`) and reads the pilot's prompt, output schema and six saved answers from `data/`; the live map reads `data/live/incidents.json`, rebuilt every day; the fonts in `fonts/` are under the SIL Open Font License |
| [`relay/`](relay/) | The card maker's relay: a Cloudflare Worker (`worker.js`, settings in `wrangler.toml`) that lets a visitor without an Anthropic API key read a report on the project's key. It passes on only the card maker's own two requests (the link fetch, and the reading call with the pilot's prompt and output schema, checked by their SHA-256 hashes), adds the key, which is kept as a Cloudflare secret and not in the repository, and keeps no copy of the report or the answer. It runs at `https://ocha-card-relay.shwetha-mangalesh.workers.dev` |
| [`.github/workflows/`](.github/workflows/) | The daily live map job (`live-map.yml`) |
| [`project/R/`](project/R/) | Scripts, numbered in run order; `countries.R` holds the settings of each pilot (HDX files, releases, area names), `hdx_helpers.R` the HDX download functions, `templates/` the two web pages before they are filled in; `18` to `20` run the live map |
| [`project/data/README.md`](project/data/README.md) | What each data file holds, with its columns and counts |
| [`project/data/processed/`](project/data/processed/) | ReliefWeb report lists for Ukraine and Syria (no text), quoted totals, the model's answers (`llm_runs/`), the attacks the model found with their SHCC match, the 50 posts of the Telegram pilot with their metadata (no text), and the outlets the live map reads (`live_sources.csv`) |
| [`project/output/`](project/output/) | Tables from the scripts, one folder per pilot and year (`social_ukr_2022/` for the Telegram pilot), used by the website; `session_info.txt` lists the R and package versions |
| [`project/docs/`](project/docs/) | Codebooks: screening (`codebook_screen_v1.md`), extraction (`codebook_extract_v2.md`; `codebook_extract_v1.md` is the earlier Ukraine-only version), and the crosswalk to SHCC and WHO SSA (`codebook_crosswalk_v0.md`) |
| [`hand-coding/`](hand-coding/) | 20 reports coded by hand and by the model, and a topic model of the 2022 reports ([`hand-coding/README.md`](hand-coding/README.md)) |

Not in the repository: the report text and the Telegram post text (they belong to their sources), and the post photos; working sheets that contain report text or SHCC event descriptions (`project/output/local/`); and the incident rows taken from the SHCC files (`project/data/processed/shcc_*_incidents.csv`), which `08` rebuilds. The SHCC *Attacks Data Codebook* (May 2019) is on [Insecurity Insight's site](https://www.insecurityinsight.org/wp-content/uploads/2019/05/2018-SHCC-Attacks-Data-Codebook-v-May-2019.pdf).

Licences: the code is under the MIT License ([`LICENSE`](LICENSE)). The data keep the terms of their sources: the three SHCC files in `project/data/raw/hdx_<iso3>/` and the tables derived from them are Insecurity Insight's data for the Safeguarding Health in Conflict Coalition, shared under CC BY-SA, as on HDX; the ReliefWeb report lists hold titles, links and dates under ReliefWeb's terms; and the oblast outlines on the website are from geoBoundaries (© OpenStreetMap contributors, Open Database License 1.0).

## Use of AI

I learnt to use AI in several ways. It can be a good assistant for many steps of policy analysis, but its value differs across the eightfold path, and some steps still need human judgement and thought.

When I defined the problem, Claude kept recasting it as the accuracy of language models, which is its own solution. I wrote the problem myself and used AI only to edit the wording and check the figures. I did not use AI to construct the alternatives or define the criteria, since these needed a deep dive into the evidence and my own judgement. The final decision is mine: once the 2025 results were in, Claude set out three ways to revise the conclusions and I chose one; it then drafted the wording of that decision and updated the figures in the projected outcomes and trade-offs. The idea of a smaller model trained for humanitarian organisations is also mine; Claude drafted its wording.

I think AI was most useful in research and analysis. It found data sources I had missed, which I checked for credibility, and summarised what WHO, SHCC, Insecurity Insight, OCHA and the UN Secretary-General say is missing from the data, with each point checked against the original documents. A model, Claude Opus 5.5, read 2,246 ReliefWeb reports on Ukraine in 2022 and Syria in 2023 for $15.43, with the results back within five minutes through the Message Batches API, and 776 reports from 2025 for $5.18, with the same prompt and codebooks.

AI also built the products. Claude Code wrote the code for the website and the toolkit, including the card maker, which calls the Claude API through a relay on Cloudflare Workers so visitors need no key of their own, and the live map, which a GitHub Actions job rebuilds every morning (its first two runs, on 16 December 2026, screened 1,459 headlines and read 73 reports for $5.70). It was also helpful in building my slides from my results.

AI produces the analysis in a short time, but a human still has to verify the analysis and the results. The model was usually right when it flagged an attack, but it missed many. 86% of the attacks it found in 2022 were already in the SHCC record (against a 43% probability of matching by coincidence), and 89% in 2025 (against 44%), yet on 20 reports I had coded myself, it caught only 1 of the 4 attacks. For the same reason, the cards on the live map are unverified, and the toolkit says so.
