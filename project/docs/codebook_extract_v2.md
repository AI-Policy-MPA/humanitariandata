# Codebook: extracting attacks on health care from incident reports (v2)

Stage 3 of the Analysis Plan (README). One codebook for every country. It is applied to the same reports as the screening codebook (`codebook_screen_v1.md`, unchanged), in the same call. A report coded `attack_hc = no` has no incidents. Any report can have totals.

Version 1 (`codebook_extract_v1.md`) was written for Ukraine: its place and perpetrator values named oblasts and Russian and Ukrainian forces. Version 2 has no country-specific values, so the same codebook can be applied to a report from any country and its output compared across countries. Its fields follow the columns of the published SHCC incident data (Insecurity Insight on HDX, 2016 to 2026 files) and the SHCC *Attacks Data Codebook* (May 2019), so that each incident the model codes can be compared field by field with the incident as SHCC coded it. The last column of each table below names the SHCC column. Fields marked "none" are not in the SHCC data; they record what responders need to know about an attack (who died, whether care stopped) and the signs that researchers use to judge whether health care was hit on purpose (Briody et al. 2018).

## Part A. The unit: one incident

An incident is one attack on health care at one place on one date, as in the SHCC data ("a unique place and time").

| | Rule |
|---|---|
| A1 | List every incident the report describes that meets the screening codebook (Part A, and rules B2 to B7). A report can describe several. |
| A2 | One incident per place and date. The same facility hit on two dates is two incidents. Two facilities in one town hit on the same day are one incident, unless the report describes them as separate attacks. |
| A3 | List an incident once, even if the report mentions it several times. |
| A4 | A total ("WHO has verified 136 attacks on health care") is not an incident. Record it under Part C. |
| A5 | Indirect harm (rule B6) and general statements (rule B8) are not incidents. |
| A6 | Record only what the report says. Do not add facts from outside the report, and do not judge intent or responsibility yourself (Part B, "How and by whom"). |
| A7 | A number is a number the report gives. Leave it empty when the report does not say; enter 0 only when the report says none. Where the report says "a" or "an" (an ambulance, a nurse), the number is 1, as in the SHCC data. |

## Part B. Fields for each incident

### When and where

| Field | Values | Rule | SHCC column |
|---|---|---|---|
| `incident_date` | `YYYY-MM-DD`, or empty | The day of the attack, if the report states it or it can be worked out from the report's date ("yesterday", "on Monday"). Empty if only the month or nothing is known. | Date |
| `incident_month` | `YYYY-MM`, or empty | The month of the attack, if known. | Date |
| `date_basis` | `stated`, `worked_out`, `month_only`, `unknown` | How the date was found. | none |
| `country` | Country name in English | The country where the attack took place, which may differ from the country the report is about. | Country |
| `admin1` | Name, or empty | The first-level administrative area (oblast, governorate, province, state or region), in standard English spelling and without the words Oblast, Governorate, Province or State. Use the town's area when only the town is named and the area is not in doubt. Empty if not known. | Admin 1 |
| `settlement` | Town, city or village, or empty | Standard English spelling. | none (coordinates are withheld) |
| `facility_name` | Name, or empty | The facility, vehicle or service as the report names it, for example "Al-Shifa Hospital" or "maternity hospital No. 3". | none |

### What was hit

| Field | Values | Rule | SHCC column |
|---|---|---|---|
| `targets` | One or more of `health_facility`, `health_transport`, `health_worker`, `patient`, `medical_supplies` | What was hit, blocked or seized. | (all columns below) |
| `facility_type` | `hospital`, `primary_care`, `mobile_clinic`, `pharmacy`, `laboratory`, `medical_warehouse`, `medical_school`, `other`, `none` | The kind of facility hit. `primary_care` is a clinic, health centre or health post. `none` when no facility was hit. | none |
| `location` | `in_facility`, `near_facility`, `road_or_checkpoint`, `other_place`, `not_stated` | Where the attack happened. `near_facility` when the strike landed nearby and the facility was affected by it. | Location of Incident; Vicinity of Health Facility Affected |
| `facility_harm` | `destroyed`, `damaged`, `none_or_unclear` | For a health facility. `destroyed` when the report says destroyed or put entirely out of use by the damage; `damaged` includes partly destroyed. | Number of Attacks on Health Facilities Reporting Destruction; ... Damaged |
| `armed_entry` | `yes`, `no` | Armed forces or armed men entered or raided a health facility. | Forceful Entry into Health Facility |
| `military_occupation` | `yes`, `no` | A health facility was occupied or taken over by armed forces. | Occupation of Health Facility |
| `supplies_looted` | `yes`, `no` | Medical supplies or equipment were looted, stolen or seized. | Affects Access to Medicines, Vaccines and Other Health Products |
| `transport_harm` | `destroyed`, `damaged`, `stolen_or_hijacked`, `none_or_unclear` | For ambulances and other health transport. | Health Transportation Destroyed; ... Damaged; ... Stolen/Hijacked |
| `transport_n` | Number, or empty | Ambulances or other health vehicles affected. | as above |
| `emergency_services` | `yes`, `no` | Ambulance crews, rescuers or other emergency medical responders were attacked. | Attacks on Emergency Medical Services |
| `children_or_maternity` | `yes`, `no` | A children's hospital, a maternity hospital or ward, or another service for children or women was hit. | Attacks on Children's Hospitals; Children's / Women's Health Services Affected |
| `utilities_hit` | `yes`, `no` | The attack itself cut or damaged the facility's power, water, heating or oxygen supply. | Hospital Utilities Affected |

### Who was harmed

| Field | Values | Rule | SHCC column |
|---|---|---|---|
| `hw_killed`, `hw_injured` | Number, or empty | Health workers killed or injured (rule A7). Health workers include ambulance crews, hospital staff and volunteers (SHCC definition). | Health Workers Killed; ... Injured |
| `hw_kidnapped`, `hw_arrested` | Number, or empty | Health workers abducted, or arrested or detained. A health worker killed in captivity is counted as kidnapped, as in SHCC. | Health Workers Kidnapped; ... Arrested |
| `patients_killed`, `patients_injured` | Number, or empty | Patients killed or injured. | none |
| `others_killed`, `others_injured` | Number, or empty | Anyone else killed or injured in the same attack, such as visitors or people nearby. | none |
| `any_death` | `yes`, `no`, `not_stated` | Was anyone killed in this incident? `no` only when the report says no one was killed. | none |

### How and by whom

| Field | Values | Rule | SHCC column |
|---|---|---|---|
| `weapon` | `air_strike`, `drone`, `missile`, `rocket`, `shelling_or_artillery`, `cluster_munition`, `mine_or_ied`, `unspecified_explosive`, `firearms`, `arson_or_other`, `no_direct_violence`, `not_stated` | As described. `air_strike` is a bomb dropped from an aircraft; mortar fire is `shelling_or_artillery`; `no_direct_violence` covers threats, arrests, obstruction and closures. | Weapon Carried/Used |
| `perpetrator_type` | `state_military`, `state_police_or_security`, `state_authorities`, `non_state_armed_group`, `unidentified_armed_men`, `multiple`, `not_stated`, `non_conflict_actor` | Who the report says carried it out. `state_military` is the armed forces of any state, the country's own or another's. `state_authorities` is an administration acting without direct violence (closure, denial of access, expulsion). `unidentified_armed_men` follows SHCC: armed men not linked to a named group or state. `non_conflict_actor` incidents are excluded by the screening codebook (rule B4) and should not be listed; the value exists so a doubtful case can be flagged. | Reported Perpetrator |
| `perpetrator_name` | Name, or empty | The force or group as the report names it, for example "Russian forces" or "Hay'at Tahrir al-Sham". | Reported Perpetrator Name |
| `intent_as_reported` | `deliberate`, `unintentional`, `disputed`, `not_stated` | What the report, or a source it quotes, says about intent. `deliberate` when it calls the attack deliberate, targeted or intentional; `unintentional` when it calls it a mistake or says the facility was not the target; `disputed` when sources disagree. Never your own judgement. | none (the 2019 codebook had "SHCC attack type"; the published files do not) |
| `intent_signs` | Zero or more of `direct_hit`, `repeat_strike`, `double_tap`, `marked_or_notified`, `precision_weapon`, `military_use_claimed`, `warning_given` | Signs the report states, each of which researchers weigh when judging intent: the facility itself was struck, not only nearby (`direct_hit`); the report says this facility was attacked before (`repeat_strike`); a second strike hit responders or the same place after a first (`double_tap`); the facility displayed a protective emblem or its location had been shared through humanitarian notification or deconfliction (`marked_or_notified`); a guided or precision weapon is named (`precision_weapon`); a party claims the facility was used for military purposes (`military_use_claimed`); a warning was given before the attack (`warning_given`). An empty list when the report states none. | none |

### Effect on care

| Field | Values | Rule | SHCC column |
|---|---|---|---|
| `service_impact` | `closed`, `partly_suspended`, `evacuated_or_patients_moved`, `continued`, `not_stated` | What happened to care at the facility after the attack, as the report says. | none |
| `days_out_of_service` | Number, or empty | Days the facility or service was out of use, if the report says. | none |
| `certainty` | `reported`, `alleged` | `alleged` when the report presents the attack as a claim ("reportedly", "according to local authorities", "allegedly"). | none |
| `summary` | Up to 20 words | What happened, in the coder's own words. No quotation from the report. | Event Description (left empty in the published files) |

## Part C. Totals

A total is a count of attacks over a period that the report attributes to an organisation, such as "WHO has verified 136 attacks on health care since 24 February". Record every distinct total in the report, whether or not the report describes a specific incident.

| Field | Values | Rule |
|---|---|---|
| `country` | Country name in English | The country the total covers. |
| `organisation` | `WHO`, `OHCHR`, `ministry_of_health`, `Insecurity_Insight_or_SHCC`, `Physicians_for_Human_Rights`, `other`, `not_stated` | Who counted. |
| `measure` | `attacks_on_health_care`, `health_facilities_damaged_or_destroyed`, `health_workers_killed`, `health_workers_injured`, `other` | What was counted. |
| `count` | Number | The number given. |
| `period_start` | `YYYY-MM-DD`, or empty | Start of the period, if given ("since 24 February 2022" is 2022-02-24). |
| `as_of` | `YYYY-MM-DD`, or empty | Date the count refers to, if given; otherwise empty. |

## Version

- v2, 2026-12-03: one codebook for all countries. Country-specific values of v1 replaced by `country`, free-text `admin1` and SHCC's perpetrator categories; fields added to follow the SHCC columns (location, armed entry, occupation, looting, transport, emergency services, children's and maternity services, utilities, kidnapped and arrested health workers) and for response: deaths of patients and others, intent as reported, signs of intent, and the effect on care. Not yet checked against hand codes.
- v1, 2026-11-29: Ukraine only (`codebook_extract_v1.md`), used for the first run on the 2022 reports.
