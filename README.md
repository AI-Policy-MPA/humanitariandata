# Surveillance of Attacks on Health Care

Applied AI for Public Policy, Fall 2026 (Prof. Han Zhang).
Shwetha Mangalesh

**Website:** <https://ai-policy-mpa.github.io/humanitariandata/> (analysis page) and <https://ai-policy-mpa.github.io/humanitariandata/toolkit.html> (Pilot OCHA toolkit), built from this repository by `project/R/12_build_site.R` and `project/R/13_build_toolkit.R`

## Guide

| Looking for | Where |
|---|---|
| The analysis for OCHA | [The analysis page](https://ai-policy-mpa.github.io/humanitariandata/) |
| What the AI pilot gives OCHA: incident cards, costs, how to rerun it | [The Pilot OCHA toolkit](https://ai-policy-mpa.github.io/humanitariandata/toolkit.html) |
| How to rebuild the pages and every table | [Run it yourself](#run-it-yourself) |
| The source of each number | [Results](#results), then [Reproducing the results](#reproducing-the-results) |
| A script or a data file | [Files and folders](#files-and-folders) |
| The codebooks the model used | [`project/docs/`](project/docs/) |

The analysis follows the eight steps of Bardach and Patashnik, in the same order here and on the analysis page:

| Step | In this README | On the analysis page |
|---|---|---|
| 1. Define the problem | [Problem Statement](#problem-statement), [Why UN OCHA](#why-un-ocha) | [1 Problem](https://ai-policy-mpa.github.io/humanitariandata/#problem) |
| 2. Assemble some evidence | [Data Sources and Evidence](#data-sources-and-evidence), [Analysis Plan](#analysis-plan), [Results](#results) | [2 Evidence](https://ai-policy-mpa.github.io/humanitariandata/#data) |
| 3. Construct the alternatives | [Alternatives](#alternatives) | [3 Options](https://ai-policy-mpa.github.io/humanitariandata/#alternatives) |
| 4. Select the criteria | [Criteria](#criteria) | [4 Criteria](https://ai-policy-mpa.github.io/humanitariandata/#criteria) |
| 5. Project the outcomes | [Projected Outcomes](#projected-outcomes) | [5 Outcomes](https://ai-policy-mpa.github.io/humanitariandata/#outcomes) |
| 6. Confront the trade-offs | [Trade-offs](#trade-offs) | [6 Trade-offs](https://ai-policy-mpa.github.io/humanitariandata/#tradeoffs) |
| 7. Decide | [What OCHA should do](#what-ocha-should-do) | [7 Decision](https://ai-policy-mpa.github.io/humanitariandata/#recommendation) |
| 8. Tell your story | [The message for OCHA](#the-message-for-ocha) | [8 Message](https://ai-policy-mpa.github.io/humanitariandata/#story) |

## Summary

| | |
|---|---|
| **Policy question** | How can the UN Office for the Coordination of Humanitarian Affairs (OCHA) obtain complete and current data on attacks on health care to guide humanitarian response decisions? |
| **Audience** | UN OCHA, in particular its Centre for Humanitarian Data |
| **Data** | Original reports posted on ReliefWeb, OCHA's own information service, read and coded with a language model; compared with the coded incident records of the Safeguarding Health in Conflict Coalition (SHCC) and the WHO Surveillance System for Attacks on Health Care (SSA) |
| **Pilot** | Ukraine, 2022; extended to Syria, 2023, and, for the release history of the SHCC record only, the occupied Palestinian territory (oPt), 2023 |
| **End Goal** | A web page for OCHA, and this repository with open-source code, and data where licenses allow, to re-run the analysis and simulations |

## Run it yourself

The website and every table in `project/output/` rebuild from this repository and public downloads, with no API keys. With R 4.3 or later, install the packages:

```r
install.packages(c("dplyr", "readr", "readxl", "stringr", "tidyr", "purrr", "httr2", "jsonlite"))
```

Then, from the top folder of the repository:

```bash
cd project
for c in ukr syr pse; do Rscript R/03_download_shcc.R $c; Rscript R/07_download_shcc_versions.R $c; Rscript R/08_shcc_versions.R $c; done
Rscript R/06_download_ukraine_boundaries.R
Rscript R/11_match_shcc.R ukr run=20261202_222807
Rscript R/11_match_shcc.R syr run=20261202_222853
Rscript R/12_build_site.R
Rscript R/13_build_toolkit.R
```

This downloads the SHCC files from HDX and the oblast outlines, matches the model's saved answers to the SHCC record, and writes both pages to `docs/`. What each script does, which SHCC files the results use, and the steps that need keys or the report text are under [Reproducing the results](#reproducing-the-results).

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
| E | AI-assisted coding to support analysts | OCHA's Centre for Humanitarian Data pilots a shared tool in which a language model screens incoming ReliefWeb reports for attacks on health care, drafts the codes for each incident, and analysts review and correct them. | Timeliness, Completeness |

## Criteria

Each alternative is judged on the criteria below. Completeness, timeliness and accuracy are the measures of the Analysis Plan; cost comes from the hand-coding test, and equity from a review of who the coding could miss.

| Criterion | Question | Measure | Evidence |
|---|---|---|---|
| Completeness | Does the record include the attacks described in OCHA's own reports? | Share of incidents found in ReliefWeb reports that are not in the SHCC record | Ukraine 2022: 51 of the 59 attacks found match an SHCC incident (same oblast, ±1 day; 43% by chance), and they cover 7% of the SHCC incidents that give an oblast. Syria 2023: 9 of 12 match in the same month (36% by chance) (results 4 and 6) |
| Timeliness | How soon after an attack is it in the record OCHA can use? | Days from the incident, or from the first ReliefWeb report, to entry in the SHCC record; growth of the published count after its first release | Entered by the end of the year: Ukraine 2022, 59%; Syria 2023, 79%; oPt 2023, 55%. Matched Ukraine attacks reached the first public release a median of 345 days after their first ReliefWeb report (results 1 and 5) |
| Accuracy | Are the codes right? | Agreement with hand codes (recall and precision for `yes`); for incident details, agreement with SHCC's coding of the same attacks, against chance | Screening, 20 hand-coded reports: recall 0.25, precision 1.00. Details: health workers killed in 6 of the 9 matched attacks where SHCC records it (29% by chance); damage no better than chance (results 3 and 7) |
| Cost | What does coding cost? | Model cost per 1,000 reports; analyst time | $17.55 per 1,000 reports (hand-coding test, standard prices); about $7 per 1,000 with the Batch API: $11.45 for 1,583 Ukraine reports and $3.99 for 663 Syria reports |
| Equity | Are some places missed more than others? | Model miss rate and record gaps in front-line and occupied areas, against the rest | Not measured in the pilots |

## Analysis Plan

The analysis follows the staged coding approach used in class. Each stage has its own codebook, and each is audited before the next one runs.

| Stage | Question | Codebook | What was done |
|---|---|---|---|
| 1. Collect | All ReliefWeb reports on the pilot country, 2022 to 2026 (`project/R/02_reliefweb_pull.R`, `05_reliefweb_combine.R`) | n/a | Ukraine: 11,062 reports (as of 28 Oct 2026). Syria: 6,919 (as of 2 Dec 2026) |
| 2. Screen | Does the report describe at least one attack on health care? (yes / no) | SHCC event criteria, *Attacks Data Codebook* (2019): `project/docs/codebook_screen_v1.md` | Run on the English reports that mention health care (`project/R/09_code_reports_llm.R`): Ukraine 2022, 122 of 1,583 coded yes; Syria 2023, 25 of 663 |
| 3. Extract | For each incident in a "yes" report: date, place, what was hit, who was harmed, weapon, perpetrator, intent as reported and signs of intent, and the effect on care | One codebook for every country, following the SHCC columns: `project/docs/codebook_extract_v2.md` | Run with stage 2: Ukraine, 176 incidents (94 dated to the day); Syria, 39 (8 dated to the day) |
| 4. Match | Is each incident already in the SHCC record, when was it entered, and are its details coded as SHCC codes them? | Same date and first-level area (the public SHCC file gives no place below it), with the share expected by chance; then detail by detail | Done for Ukraine 2022 and Syria 2023 (`project/R/11_match_shcc.R`); every SHCC release for Ukraine 2022, Syria 2023 and oPt 2023 compared (`project/R/08_shcc_versions.R`) |
| 5. Audit | Check the model's codes against people | Same codebooks | Screening: the 20 reports coded by hand. Extraction: SHCC's analysts' coding of the same attacks (stage 4) |

What this tells OCHA:

- **Completeness:** the share of incidents described in OCHA's own reports that are missing from the coded record (Alternatives A and D).
- **Timeliness:** the number of days between a report appearing on ReliefWeb and the incident being entered in the SHCC record (Alternatives B and C).
- **Model performance:** how often the model's screening misses an attack or flags a report that has none, and how often its codes agree with mine. This is the projected outcome for Alternative E.

ReliefWeb content belongs to its original sources, so this repository stores report links, identifiers and codes, not the full report text.

## Results

Figures and tables are on the website; each result names the file it comes from, in `project/output/` (one folder per pilot: `ukr_2022/`, `syr_2023/`, `pse_2023/`) or `project/data/processed/`. Model results are from the runs of 2 Dec 2026.

**1. The published record arrives late and keeps changing.** Incidents of the pilot year in the first HDX release and now, and how many were entered by the end of that year:

| Pilot | First release | Incidents then | Incidents in the current file | Entered by 31 Dec of the year | Median days, attack to entry |
|---|---|---|---|---|---|
| Ukraine 2022 | v. 21 Feb 2023 | 707 | 981 | 59% | 189 |
| Syria 2023 | v. May 2024 | 41 | 48 | 79% | 22.5 |
| oPt 2023 | v. May 2024 | 761 | 1,191 | 55% | 20 |

For Ukraine the count rose with each release (781 in May 2023, 937 in May 2025) except May 2026 (921), and 619 of today's 981 were in the first release. Entries arrive in batches, so part of the delay may be back-filling. Syria's May 2025 release held 61 incidents for 2023, 16 of which are no longer in the current file. In oPt, 798 of the 1,191 incidents are in the Gaza Strip, 787 of them from 7 October. Source: `shcc_versions.csv`, `shcc_entry_timing.csv`, `shcc_first_release.csv` in each pilot folder.

**2. ReliefWeb carried running totals at the time.** 93 reports dated 24 Feb 2022 to 28 Feb 2023 quote a total of attacks on health care in Ukraine, most of them WHO's count of verified attacks: 72 in March 2022, 323 in June and 715 in December. The totals were found with a fixed text pattern. The model recorded a WHO total in all 57 reports where the pattern found one (the same number in 52) and in 67 more that the pattern missed. Source: `project/data/processed/reliefweb_quoted_totals.csv`, `project/output/ukr_2022/llm_totals_check.csv`.

**3. In the screening test the model and the hand codes disagreed on what counts.** On the 20 reports coded by hand, the model agreed in 17 (accuracy 0.85; always answering no scores 0.80), with recall 0.25 and precision 1.00. All three disagreements are reports that describe attacks only in general terms or as totals, which rule B2 codes `no`. The full run gave the same codes for the 20. Source: `hand-coding/README.md`, `project/output/ukr_2022/llm_hand_code_check.csv`.

**4. In Ukraine, most attacks the reports describe are already in the SHCC record.** The model read the 1,583 English 2022 reports that mention health care and coded 122 `yes`; they list 176 incidents. After removing repeats (the Mariupol maternity hospital strike of 9 March is in 19 reports), 59 attacks have a date and an oblast. Each is matched to an SHCC incident in the same oblast within a set number of days, closest dates first, each SHCC incident used once.

*Why the matches are compared with chance.* The public SHCC file gives only the date and oblast of each incident, not the town or a description. A match therefore shows that a model attack and an SHCC incident fall in the same oblast on nearby dates, not that they are the same attack. Where SHCC records many incidents, different attacks pair up often: from 24 Feb to 31 Dec 2022, a period of 311 days, SHCC records 130 incidents in Donetsk and 125 in Kharkiv, about one every 2 to 3 days. A high match rate on its own could reflect how busy an oblast was rather than the model finding the attacks in the record.

*How chance is measured.* The matching is run eight more times, with every attack moved 7, 14, 21 or 28 days earlier or later, and the share matched is averaged over the eight runs. A moved attack keeps its oblast and stays within four weeks of its real date, on the same day of the week, so it meets SHCC incidents about as often as a real attack in that place and period would. But it is too far from its own incident to match it, so whatever it matches is a different attack. The share matched with moved dates is the "By chance" column: the match rate expected from how busy each oblast was alone. In Donetsk and Kharkiv it is about half (54% and 55% within ±1 day); across all 59 attacks, 43%. The actual share within ±1 day is 86%, twice the chance share, and that gap is the evidence that the matches are real. Within ±7 days, a date moved by 7 days can still reach its own incident, so the chance share in that row is too high; ±1 day is the main result.

| Dates within | Attacks matched | Share | By chance |
|---|---|---|---|
| The same day | 44 of 59 | 75% | 22% |
| ±1 day | 51 of 59 | 86% | 43% |
| ±3 days | 56 of 59 | 95% | 57% |
| ±7 days | 58 of 59 | 98% | 76% |

Part of the match is circular: the 21 attacks that reached ReliefWeb only through Insecurity Insight's own updates all match; of the other 38, 30 match (79%, against 44% by chance). Of the 8 not matched, 2 repeat a matched attack, 4 fall within a day of an SHCC incident with no oblast, and 2 have no SHCC incident nearby (a pharmaceutical warehouse in Mykolaiv, 17 Oct 2022, and a second spelling of the matched Vilniansk maternity hospital strike). The 59 cover 51 of the 721 SHCC incidents from 24 Feb 2022 that give an oblast (7%). Source: `project/output/ukr_2022/llm_match.csv`, `llm_by_source.csv`, `project/data/processed/llm_events_ukr_2022.csv`.

**5. ReliefWeb carried attacks within a week; the first public release came about a year later.** The first ReliefWeb report came a median of 7 days after the attack. For the 51 matched attacks, Insecurity Insight entered the incident a median of 27 days after that report, and the first HDX release that held it came a median of 345 days after it. Source: `project/output/ukr_2022/llm_timeliness.csv`.

**6. In Syria the reports date few attacks to the day.** The model read the 663 English 2023 reports on Syria that mention health care and coded 25 `yes`, with 39 incidents, only 8 dated to the day; most come from monthly summaries. After removing repeats, 12 attacks have a governorate (7 dated to the day, 5 to the month). By day, 3 of the 7 match (12% by chance); by month, 9 of the 12 (75%, against 36%). Chance is measured as in result 4; for the match by month, the dates are moved 1, 2 and 3 months earlier and later. The 9 cover 20% of the 46 SHCC incidents of 2023 that give a governorate. Source: `project/output/syr_2023/llm_funnel.csv`, `llm_match.csv`, `project/data/processed/llm_events_syr_2023.csv`.

**7. Who was harmed is picked up well above chance; damage is not.** For the 51 matched Ukraine attacks, each detail is set beside the SHCC column for the same thing. Some details are common enough that two different attacks often share them. So the agreement is compared with chance as in result 4: the pairs formed when the dates are moved 1 to 4 weeks are different attacks in the same oblast, and how often they share a detail is what base rates alone give. For example, where SHCC places an attack at a health building, the model's attack in a moved-date pair is also at one 67% of the time. Where SHCC records the detail, the model's reports also show it for:

| Detail (SHCC column) | Model also | By chance |
|---|---|---|
| Health workers killed | 6 of 9 (67%) | 29% |
| Health workers injured | 4 of 8 (50%) | 22% |
| Attacks on emergency medical services | 5 of 11 (45%) | 8% |
| Children's or women's health services | 7 of 15 (47%) | 27% |
| At a health building (Location of Incident) | 29 of 37 (78%) | 67% |
| Facility damaged or destroyed | 23 of 37 (62%) | 62% |
| Facility destroyed | 0 of 5 | 6% |

The weapon group agrees in 39 of 43 attacks (91%; 72% by chance). The perpetrator agrees whenever both name one, but so do the chance pairs, since almost all attacks in Ukraine are attributed to a state force. Syria has too few matches to compare. Source: `project/output/ukr_2022/llm_fields.csv`.

**8. The reports hold details responders need that the public record does not.** Of the 59 Ukraine attacks, the reports state whether anyone was killed for 29 (someone was, in 24), at least one sign used to judge intent for 29 (the facility itself struck, 27; struck before, 4; a second strike on responders, 1; a marked or notified facility, 1), and what happened to care for 7. Of the 12 Syria attacks, 3 state deaths and 5 a sign of intent. The public SHCC file holds none of these. Source: `project/output/ukr_2022/llm_response.csv`, `llm_forces.csv`, and the same files for `syr_2023/`.

**Limits.** Whether each match is the same attack: the public SHCC file gives no place below the first-level area and no description, so some pairs are chance; the moved-date baseline measures how many. Repeats are flagged only where reports spell the town the same way: of the 2 Ukraine attacks with no SHCC incident nearby, one (Vilnyansk, 22 Nov 2022) is probably the matched Vilniansk maternity hospital strike under another spelling, which would leave one, the Mykolaiv warehouse. The figures keep the matching as run. Whether incidents without a day (77 of the 171 in Ukraine) or described only in attached PDFs or in other languages would change the picture, how the method does in other years and in oPt, and the equity criterion.

## Projected Outcomes

Each alternative is projected on each criterion from the results above. Cells marked *projection* are judgments drawn from those results; *not measured* marks what the pilots did not test.

| Alternative | Completeness | Timeliness | Accuracy | Cost | Equity |
|---|---|---|---|---|---|
| **A. Let present trends continue** | Most attacks found in ReliefWeb are already in the record: 51 of 59 in Ukraine (43% by chance) and 9 of 12 in Syria (36% by chance); 2 Ukraine attacks have no SHCC incident nearby (results 4 and 6) | Entered by 31 Dec of the year: Ukraine 59%, Syria 79%, oPt 55%. Matched Ukraine attacks reached the first public release a median of 345 days after their first ReliefWeb report (results 1 and 5) | Analysts' coding, the reference for the other alternatives | No new cost | Not measured |
| **B. More analysts** | Could add incidents from sources not coded now (*projection*) | Could shorten entry, a median of 189 days from attack to entry in Ukraine 2022, but not the time to each release (*projection*) | As A | Staff cost not estimated | Not measured |
| **C. Two-speed release** | No change | Matched Ukraine attacks were entered a median of 27 days after their first ReliefWeb report; a core record released soon after entry could make them public in about a month rather than about a year (*projection*) | Core fields only (date, first-level area, type of attack), which analysts already code | Low: a release standard on HDX, no new coding (*projection*) | Not measured |
| **D. Pool the sources** | Likely the largest gain: WHO's and Insecurity Insight's records shared 33 of 254 events in 2017 (Parada et al., 2023) (*projection*) | Slower at first, while a shared codebook and de-duplication are agreed (*projection*) | Depends on the shared codebook (not measured) | High: coordination across four organizations (not estimated) | Not measured |
| **E. AI-assisted coding to support analysts** | An early signal rather than more coverage: the attacks found in ReliefWeb cover 7% of SHCC's Ukraine 2022 incidents with an oblast and 20% of Syria's 2023 incidents with a governorate (results 4 and 6) | The first ReliefWeb report came a median of 7 days after the attack, and each pilot year was coded in one batch run (result 5) | Screening: precision 1.00, recall 0.25 on 20 hand-coded reports. Details: who was harmed well above chance; damage no better than chance (results 3 and 7) | About $7 per 1,000 reports with the Batch API; analyst review time not measured | Not measured |

## Trade-offs

Each alternative is strong in one place and weak in another. Three tensions decide the choice.

- **The delay is in publishing.** Insecurity Insight entered the matched Ukraine attacks a median of 27 days after the first ReliefWeb report, but the first public release that held them came a median of 345 days after it. That favours a faster release (C) over more analysts (B).
- **Fast, but it misses attacks.** The model is fast and cheap, but it found only 1 of the 4 reports coded by hand as describing an attack, and on damage it agrees with SHCC's coding no more often than chance. Analysts still have to review what it drafts (E).
- **More coverage costs more effort.** The attacks found in ReliefWeb reports cover 7% of SHCC's Ukraine 2022 incidents that give an oblast, and 21 of the 59 reached ReliefWeb only through Insecurity Insight's own updates. Pooling the sources (D) would close more of the gap, but asks the most of partners.

Which weighs more depends on the use: an operational alert needs speed; an annual advocacy report needs completeness. This analysis gives timeliness the most weight, because the delay sits in publication, which OCHA can change. Equity matters too, but it was not measured for any alternative.

## What OCHA should do

Publish a fast core record of each attack, and let a model help analysts read the reports.

| | Alternative | What it means |
|---|---|---|
| **Do first** | C. Two-speed release | Agree with Insecurity Insight to publish a core record on HDX (date, area and type of attack) soon after each incident is entered, and keep the full coding for the regular release. It uses fields analysts already code, so the cost is low. |
| **Add alongside** | E. AI to assist analysts | Screen new ReliefWeb reports with a model and draft incident cards, including response details the public file does not hold. Analysts verify every card; damage and perpetrator are never coded without review. About $7 per 1,000 reports read in the two pilots. |
| **Not now** | B. More analysts; D. Pool the sources | Entry is not the main delay (B). Pooling gives the largest gain at the highest cost; revisit once a shared core record exists (D). |

Left open: whether some places are missed more than others (equity); how the method does in other years, other languages and attached PDFs; and whether SHCC's current file on HDX, now updated in place, has already shortened the year-long wait. If it has, part of C is already in place and the case shifts toward E.

## The message for OCHA

The record of attacks on health care is mostly complete, but about a year late. OCHA can publish it faster, and a model can help analysts read OCHA's own reports.

Attacks on health care are rising faster than analysts can code the reports. OCHA publishes the record that Insecurity Insight compiles for SHCC on HDX, and that record is meant to guide the medical response, support accountability and inform protection and access decisions.

For Ukraine in 2022, the record was mostly complete: 86% of the attacks a model found in OCHA's own ReliefWeb reports match an SHCC incident, against 43% by chance. But it was late. Reports appeared a median of 7 days after an attack, and Insecurity Insight entered the attacks a median of 27 days after the first report, yet the first public release that held them came a median of 345 days after it.

So the fastest fix is in publishing, not coding: a short core record on HDX soon after entry. A model can add an early signal and details the public file leaves out, such as whether anyone was killed, at about $7 per 1,000 reports, as long as analysts check its work. It misses attacks described only in general terms, and it does not replace the record.

## Reproducing the results

The commands are in [Run it yourself](#run-it-yourself). The versions of R and of each package that produced the results are in `project/output/session_info.txt`, written by `R/14_session_info.R`.

`03`, `06` and `07` download the SHCC files from HDX and the oblast outlines from geoBoundaries (OpenStreetMap, Open Database License 1.0) into `project/data/raw/`, which is not in the repository. If HDX answers with a firewall challenge, `03` and `07` wait and retry, then stop with a message; run them again later. `11` matches the saved model answers in `project/data/processed/llm_runs/` to the SHCC files; `run=` names the model run the results use (without it, `11` takes the latest run for the pilot). `12` and `13` write the two pages in `docs/`. HDX updates the current SHCC files in place, so a later download can change the newest counts, entry dates and matches; the results use the files updated on HDX on 7 Dec 2026 (Ukraine), 23 Nov 2026 (Syria) and 30 Nov 2026 (oPt). The size and MD5 checksum of each file used are in the `current` row of `project/output/<pilot>/shcc_versions.csv`, so a new download can be checked against them.

These steps need keys or the report text, which is not in the repository. Their outputs are saved, so they are not needed to rebuild the website. A new run of `09` sends the same prompt and settings, but the temperature cannot be set on this API version, so the model's codes can differ from run to run; the results use the saved runs.

| Script | Needs | Output in the repository |
|---|---|---|
| `project/R/02_reliefweb_pull.R` | A ReliefWeb app name (`RELIEFWEB_APPNAME`); run once per country and year, for example `Rscript R/02_reliefweb_pull.R syr 2023` | None (report text stays in `project/data/raw/`) |
| `project/R/05_reliefweb_combine.R` | The downloads from `02`; for example `Rscript R/05_reliefweb_combine.R syr 2022 2026` | `project/data/processed/reliefweb_<iso3>_2022_2026_reports.csv`, `project/output/reliefweb_<iso3>_2022_2026_summary.csv` |
| `project/R/10_quoted_totals.R` | The report text | `project/data/processed/reliefweb_quoted_totals.csv` |
| `project/R/09_code_reports_llm.R` | The report text and `ANTHROPIC_API_KEY`; costs money (about $7 per 1,000 reports); for example `Rscript R/09_code_reports_llm.R syr 2023 --estimate`, then `--submit` and `--collect --wait` | `project/data/processed/llm_runs/`: the model's answer for each report, the incidents and totals, the exact prompt and output schema, and the batch settings |
| `hand-coding/R/01_sample_20.R` to `05_topic_model.R` | The 2022 report text; `03` also needs `ANTHROPIC_API_KEY`; packages `openxlsx`, `tm`, `topicmodels` and `slam` | `hand-coding/data/processed/`, `hand-coding/output/` |

## Files and folders

| Path | What it is |
|---|---|
| [`LICENSE`](LICENSE) | MIT License for the code; the data keep the terms of their sources (below) |
| [`AGENTS.md`](AGENTS.md), [`CLAUDE.md`](CLAUDE.md) | Instructions for a coding agent working in this repository (`CLAUDE.md` imports `AGENTS.md`) |
| [`TASK.md`](TASK.md) | A task for a collaborator: checking a sample of the totals found in ReliefWeb reports |
| [`docs/`](docs/) | The website (GitHub Pages): `index.html` (analysis page), `toolkit.html` (Pilot OCHA toolkit) and `img/` (photos, with credits on each page) |
| [`project/R/`](project/R/) | Scripts, numbered in run order; `countries.R` holds the settings of each pilot (HDX files, releases, area names), `hdx_helpers.R` the HDX download functions, `templates/` the two web pages before they are filled in |
| [`project/data/README.md`](project/data/README.md) | What each data file holds, with its columns and counts |
| [`project/data/processed/`](project/data/processed/) | ReliefWeb report lists for Ukraine and Syria (no text), quoted totals, the model's answers (`llm_runs/`), and the attacks the model found with their SHCC match |
| [`project/output/`](project/output/) | Tables from the scripts, one folder per pilot, used by the website; `session_info.txt` lists the R and package versions |
| [`project/docs/`](project/docs/) | Codebooks: screening (`codebook_screen_v1.md`), extraction (`codebook_extract_v2.md`; `codebook_extract_v1.md` is the earlier Ukraine-only version), and the crosswalk to SHCC and WHO SSA (`codebook_crosswalk_v0.md`) |
| [`hand-coding/`](hand-coding/) | 20 reports coded by hand and by the model, and a topic model of the 2022 reports ([`hand-coding/README.md`](hand-coding/README.md)) |

Not in the repository: the report text (it belongs to its sources); working sheets that contain report text or SHCC event descriptions (`project/output/local/`); and the SHCC files and the incident rows taken from them (`project/data/processed/shcc_*_incidents.csv`), which are public on HDX under CC BY-SA and downloaded or rebuilt by the scripts, because Insecurity Insight's terms for academic use are not yet confirmed. The SHCC *Attacks Data Codebook* (May 2019) is on [Insecurity Insight's site](https://www.insecurityinsight.org/wp-content/uploads/2019/05/2018-SHCC-Attacks-Data-Codebook-v-May-2019.pdf).

Licences: the code is under the MIT License ([`LICENSE`](LICENSE)). The data keep the terms of their sources: tables derived from the SHCC files are shared under CC BY-SA, as the files are on HDX; the ReliefWeb report lists hold titles, links and dates under ReliefWeb's terms; and the oblast outlines on the website are from geoBoundaries (© OpenStreetMap contributors, Open Database License 1.0).

## Use of AI

**Week 3, problem definition.** AI did not help me define the problem; however, it did help me rethink and refine the phrasing once I had it defined. Even that took multiple attempts and prompts. My first prompt returned with a response completely redefining my problem statement. Later drafts then reframed the problem as the untested accuracy of language models. Each response I noticed, embedded the solution, which is exactly what the eight-fold path asks that you not do. I rejected all of them and had to state the problem in my own words before Claude produced revisions that were usable. That took well over 6 prompts, and Claude kept drifting back towards including its own answer. Where it helped was the reframing. It helped me break up long sentences, replaced some casual phrasing, and also verified the 2024 figures against the published reports the links to which I had shared with it. I think AI for this has helped as an editing tool rather than with thinking process.

**Week 4, data sources & defining alternatives.** AI was really helpful this time to review additional data sources that I had not identified previously. I did review them to inclusion and credibility. With respect to defining alternatives, AI was not particularly helpful. I did run an experimental setup this time with subagents running in parallel to see what I could gain from splitting my task. 
