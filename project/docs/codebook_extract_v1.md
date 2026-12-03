# Codebook: extracting attacks on health care from ReliefWeb reports (v1)

Stage 3 of the Analysis Plan (README). Applied to the same reports as the screening codebook (`codebook_screen_v1.md`), in the same call. A report coded `attack_hc = no` has no incidents. Any report can have totals.

The fields follow the draft crosswalk (`codebook_crosswalk_v0.md`, section 6), reduced to what can be matched to the SHCC Ukraine incident file: date, oblast, place, what was hit, health workers killed or injured, weapon and perpetrator.

## Part A. The unit: one incident

An incident is one attack on health care at one place on one date, as in the SHCC data ("a unique place and time"; 2019 codebook, p. 2).

| | Rule |
|---|---|
| A1 | List every incident the report describes that meets the screening codebook (Part A, and rules B2 to B7). A report can describe several. |
| A2 | One incident per place and date. The same facility hit on two dates is two incidents. Two facilities in one town hit on the same day are one incident, unless the report describes them as separate attacks. |
| A3 | List an incident once, even if the report mentions it several times. |
| A4 | A total ("WHO has verified 136 attacks on health care") is not an incident. Record it under Part C. |
| A5 | Indirect harm (rule B6) and general statements (rule B8) are not incidents. |

## Part B. Fields for each incident

| Field | Values | Rule |
|---|---|---|
| `incident_date` | `YYYY-MM-DD`, or empty | The day of the attack, if the report states it or it can be worked out from the report date ("yesterday", "on Monday"). Empty if only the month or nothing is known. |
| `incident_month` | `YYYY-MM`, or empty | The month of the attack, if known. |
| `date_basis` | `stated`, `worked_out`, `month_only`, `unknown` | How the date was found. |
| `oblast` | One of the 24 oblasts, `Kyiv city`, `Crimea`, or `No Information` | The oblast the attack took place in. Use the town's oblast when only the town is named and its oblast is not in doubt. Sevastopol is `Crimea`. |
| `settlement` | Town, city or village, or empty | Standard English spelling (Kharkiv, Mykolaiv, Mariupol). |
| `facility` | Name or type, or empty | As the report gives it, for example "maternity hospital No. 3" or "ambulance". |
| `targets` | One or more of `health_facility`, `health_transport`, `health_worker`, `patient`, `medical_supplies` | What was hit, blocked or seized. |
| `facility_harm` | `destroyed`, `damaged`, `occupied_or_entered`, `none_or_unclear` | For a health facility. `none_or_unclear` when no facility was hit or the harm is not described. |
| `hw_killed`, `hw_injured` | Number, or empty | Health workers killed or injured in this incident. Empty when the report does not say; 0 only when it says none. |
| `weapon` | `air_strike`, `missile`, `drone`, `shelling_or_artillery`, `rocket`, `firearms`, `mine_or_unexploded`, `unspecified_explosive`, `no_direct_violence`, `other`, `not_stated` | As described. Shelling, artillery and mortar fire are `shelling_or_artillery`. |
| `perpetrator` | `russian_forces`, `ukrainian_forces`, `unidentified_armed_actor`, `non_conflict_actor`, `not_stated` | Who the report says carried it out. `non_conflict_actor` incidents are excluded by the screening codebook (rule B4) and should not be listed; the value exists so a doubtful case can be flagged. |
| `certainty` | `reported`, `alleged` | `alleged` when the report presents the attack as a claim ("reportedly", "according to local authorities", "allegedly"). |
| `summary` | Up to 20 words | What happened, in the coder's own words. No quotation from the report. |

## Part C. Totals

A total is a count of attacks over a period that the report attributes to an organisation, such as "WHO has verified 136 attacks on health care since 24 February". Record every distinct total in the report, whether or not the report describes a specific incident.

| Field | Values | Rule |
|---|---|---|
| `organisation` | `WHO`, `OHCHR`, `Ministry_of_Health_Ukraine`, `Insecurity_Insight_or_SHCC`, `Physicians_for_Human_Rights`, `other`, `not_stated` | Who counted. |
| `measure` | `attacks_on_health_care`, `health_facilities_damaged_or_destroyed`, `health_workers_killed`, `health_workers_injured`, `other` | What was counted. |
| `count` | Number | The number given. |
| `period_start` | `YYYY-MM-DD`, or empty | Start of the period, if given ("since 24 February" is 2022-02-24). |
| `as_of` | `YYYY-MM-DD`, or empty | Date the count refers to, if given; otherwise empty. |

## Version

- v1, 2026-11-29: written for the first run of stage 3 on the 2022 reports, from the crosswalk (v0) and the SHCC 2019 codebook. Not yet checked against hand codes.
