# Task: check a sample of the totals found in ReliefWeb reports

## Background

`project/R/10_quoted_totals.R` finds totals of attacks on health care in Ukraine that ReliefWeb reports quoted at the time, such as "WHO has verified 43 attacks on health care since 24 February". It uses a fixed text pattern, not a person or a model, and nobody has checked its results against the reports yet. The website's chart "Attacks on health care in Ukraine since 24 February 2022, as recorded by each date" uses them (README, result 2).

## What to do

1. Write `project/R/14_check_quoted_totals.R`. It draws 20 rows at random from `project/data/processed/reliefweb_quoted_totals.csv` with `set.seed(20261203)` and `dplyr::slice_sample(n = 20)`, and writes them to `project/data/processed/quoted_totals_check.csv` with four empty columns: `count_correct`, `organisation_correct`, `measure_correct`, `note`.
2. For each of the 20 rows, open the report at its `url` (the ReliefWeb page; do not open attached PDFs) and fill in:
   - `count_correct`: `yes` if the page states this number as a total of attacks for Ukraine, `no` if not.
   - `organisation_correct`: `yes`, `no` or `unclear`: is the total attributed to the organisation in `organisation`?
   - `measure_correct`: `yes` or `no`: is it a total of attacks on health care or on health facilities, as in `measure`, and not, for example, of health workers killed?
   - `note`: anything that explains a `no` or `unclear`.
3. In `project/docs/quoted_totals_check.md`, give the share of the 20 rows correct on each column, and list the errors.

The checking in step 2 is done by reading the page, by a person. An agent can write the script and the sheet.

## Files to use

`README.md`, `AGENTS.md`, `project/data/processed/reliefweb_quoted_totals.csv`, `project/R/10_quoted_totals.R` (to see the pattern).

## Files not to touch

Everything else. In particular, do not edit `project/data/processed/reliefweb_quoted_totals.csv` or `project/R/10_quoted_totals.R`, and do not run scripts that need API keys.

## What finished looks like

- `project/R/14_check_quoted_totals.R` runs from the `project/` folder and writes the 20-row sheet.
- `project/data/processed/quoted_totals_check.csv` has all 20 rows filled in.
- `project/docs/quoted_totals_check.md` reports the three shares and the errors.
- A list of every point where `README.md`, `AGENTS.md` or this file did not say what to do, and what was assumed.
