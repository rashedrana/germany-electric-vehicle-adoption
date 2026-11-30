# ETL Pipeline — Germany EV Adoption

How the data behind this project (and its Power BI dashboard) gets from the
published sources to the files in this repository. The pipeline was
informal when the project was built — a download script, an analysis
script and a one-off build of the Power BI CSVs with no saved builder.
This document and `src/etl_pipeline.py` formalise it, so anyone can
rebuild every derived file from the source downloads in `data/` and
check the result.

## Overview

```
SOURCE                     EXTRACT                  TRANSFORM                LOAD
Our World in Data    --->  download_data.py  --->   analysis.py        ---> data/analysis_subset.csv
electric-car-sales                               etl_pipeline.py           outputs/results.json
(IEA Global EV Outlook)                                                     outputs/germany_yearly.csv
Our World in Data    --->  download_data.py  --->   analysis.py        ---> outputs/regression_2022.csv
electric-car-sales-share                                                     (59 countries, 2022)
(IEA Global EV Outlook)
OWID CO2 dataset     --->  download_data.py  --->   analysis.py        ---> (GDP per capita inside
(gdp / population)                                                       regression_2022.csv)
OWID downloads       --->  etl_pipeline.py   --->   (no network)       ---> dashboard/powerbi/data/
+ regression_2022.csv                                                       DimCountry(_Full).csv
                                                                            DimYear.csv, DimIndicator.csv
                                                                            FactCountryYear(_Full).csv
                                                                            FactIndicator(_Full).csv
```

| Stage | Tool | Input | Output |
|---|---|---|---|
| Source | Our World in Data, CC BY, compiled from the IEA Global EV Outlook (sales + share) and the World Bank (GDP per capita in the CO2 dataset); accessed November 2026 | OWID grapher CSVs (`ourworldindata.org/grapher/electric-car-sales.csv`, `.../electric-car-sales-share.csv`), OWID CO2 data (`github.com/owid/co2-data`) | `data/ev-sales.csv` (823 rows), `data/ev-share.csv` (817 rows), `data/owid-co2-data.csv` |
| Extract | `src/download_data.py` | The three URLs above | The files above, stored in `data/` |
| Transform (paper) | `src/analysis.py` | `data/ev-sales.csv`, `data/ev-share.csv`, `data/owid-co2-data.csv` | `data/analysis_subset.csv` (11 entities × 2010–2025, 175 rows), `outputs/results.json`, `outputs/germany_yearly.csv`, `outputs/regression_2022.csv` |
| Transform (model) | `src/etl_pipeline.py` | The OWID files + `outputs/regression_2022.csv` (no network) | Star-schema CSVs in `dashboard/powerbi/data/` (see below) |
| Load (SQL) | `src/build_db.py` | `data/analysis_subset.csv`, `data/owid-co2-data.csv` | `ev.db` (SQLite), `outputs/sql_results.md` |
| Load (figures) | `src/figures.py` | `data/analysis_subset.csv`, `outputs/results.json` | `outputs/figures/*.png` |
| Load (dashboard) | `dashboard/` build (template + data) | `data/analysis_subset.csv`, star-schema CSVs | `dashboard/index.html` (+ `dashboard/data.json`), `dashboard/powerbi/` |

## Rebuilding everything

```bash
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt        # pandas, numpy, scipy, statsmodels, matplotlib, ...
python src/download_data.py            # fetch the OWID downloads into data/ (needs network)
python src/analysis.py                 # headline statistics -> outputs/results.json (also writes regression_2022.csv)
python src/etl_pipeline.py             # rebuild the star-schema CSVs (validates against the committed files)
python src/build_db.py                 # SQLite db + SQL results -> outputs/sql_results.md
python src/figures.py                  # figures -> outputs/figures/
```

`python src/etl_pipeline.py --validate-only` rebuilds all nine derived
tables in memory and compares them with the committed files without writing
anything. Current result: **exact reproduction** — every table matches
with maximum absolute difference 0.0 (see the tolerances below).
A rebuild into a fresh directory
(`python src/etl_pipeline.py --out-dir /tmp/ev-etl-rebuild`)
is byte-for-byte identical to all nine committed files.

Verified with Python 3.12.3, pandas 2.1.4, numpy 1.26.4, on 2026-11-30.

## Transform rules (star schema)

These rules were reverse-engineered from the committed files and verified
by `etl_pipeline.py --validate-only` on 2026-11-30:

- **Grain.** `FactCountryYear`: one row per country × year, 2010–2025
  (10 countries × 16 years = 160 cells minus Denmark 2010 = 159 rows).
  `FactIndicator`: one row per country × year × indicator (159 rows
  each for indicators 1 and 2 = 318 rows). `FactCountryYear_Full`:
  one row per sales row in the OWID file (823 rows). `FactIndicator_Full`:
  823 rows for indicator 1 (sales), 817 for indicator 2 (share) and
  59 for indicator 3 (GDP per capita 2022) = 1,699 rows.
- **Inclusion rule — panel tables.** The panel is the 9 peer countries
  (Germany, France, UK, Netherlands, Denmark, Norway, China, USA,
  Sweden) plus the EU27 aggregate. The World aggregate is kept in the
  paper extract (`analysis_subset.csv`, 175 rows) but not in the
  star-schema panel tables (159 rows). Denmark's sales series starts
  in 2011, so Denmark 2010 has no row anywhere — that is the only
  missing panel cell. No values are filled: the 6 sales rows with no
  share (Bulgaria 2020, Lithuania 2018, Rest of World 2013/2015/2019/
  2022) keep `EVShare_Pct`, `ImpliedTotalMarket` and `YoYGrowth_Pct`
  empty in the full table, and `FactIndicator_Full` has no indicator-2
  row for them (817 of 823).
- **Countries.** `DimCountry_Full` keys are the 64 entities of the
  sales file sorted by country name (Australia AUS = 1 … World
  OWID_WRL = 64; Germany DEU = 21). `DimCountry` is the 10 panel
  entities with the same keys. `EntityType` is "Aggregate" when the
  code starts with `OWID_` (EU27, Europe, World) or the entity is
  "Rest of World", otherwise "Country". "Rest of World" has no ISO
  code, so its `ISO_Code` is empty (key 45). Country names are the
  OWID entity names, unchanged.
- **Years and phases.** `DimYear` covers 2010–2025 with the paper's
  phases: Take-off 2010–2019, Boom 2020–2022, Subsidy shock 2023–2024,
  Rebound 2025.
- **Indicators.** Key 1 is EV sales ("Electric cars sold (BEV +
  PHEV)", `EV_SALES`, cars), key 2 is EV share ("Share of new cars
  that are electric", `EV_SHARE`, % of new cars), key 3 is GDP per
  capita 2022 ("GDP per capita (2011 int-$), 2022 cross-section",
  `GDPPC_2022`, 2011 int-$) — it exists only in the 2022
  cross-section, so it appears only in `FactIndicator_Full`.
- **Derived columns (wide tables), exactly as in the original build:**
  - `EVShare_Pct` = the OWID share **rounded to 4 dp** with Python's
    `round()`. The 22 sub-0.001% shares in the full table differ from
    the raw OWID values (e.g. Brazil 2010: 0.00035 → 0.0003, Brazil
    2011: 0.00028 → 0.0003). Panel countries are unaffected — their
    raw shares are already 4 dp clean. Note the banker's-rounding
    case: 0.00035 rounds to 0.0003 because the float is
    0.00034999… .
  - `ImpliedTotalMarket` = round(sales / (rounded share / 100)), whole
    cars, computed from the **rounded** share (0 mismatches across
    all 817 rows with a share, vs 22 mismatches using the raw share).
    It is an integer in `FactCountryYear` (no missing shares in the
    panel) and a float in `FactCountryYear_Full` (6 missing shares),
    so the CSV shows "14400000" in the panel file and "803279.0" in
    the full file.
  - `CumulativeEVSales` = running sum of sales per entity over its
    available years, stored as a float ("1440.0").
  - `YoYGrowth_Pct` = round((sales / previous-calendar-year sales −
    1) × 100, 1). It is null when the previous **calendar** year is
    missing, not just when the previous available row is older: 68
    nulls in the full table — one per entity's first year (64) plus 4
    after gap years (Indonesia 2013 and 2017, Russia 2015, Vietnam
    2021).
- **Long tables.** Both are sorted by (IndicatorKey, CountryKey,
  YearKey): all indicator-1 rows, then indicator-2, then indicator-3.
  The panel long table is built from the panel wide table, so its
  indicator 2 is the rounded share. **Known quirk:** the full long
  table's indicator 2 stores the **raw** OWID share (all 817 rows
  match the source file; only 795 match the rounded value) — the
  original build evidently built it from the source files while the
  wide tables round to 4 dp. This pipeline reproduces that exactly.
  Indicator 3 is GDP per capita from `outputs/regression_2022.csv`
  (59 countries, the paper's regression sample), taken at full
  precision.
- **Row order.** Wide tables are sorted by (CountryKey, YearKey);
  long tables by (IndicatorKey, CountryKey, YearKey); the paper
  extract by (Code, Year); dimensions by key.

## Verified row counts

| Table | Rows | Grain |
|---|---|---|
| `data/analysis_subset.csv` | 175 | 11 entities × 16 years minus Denmark 2010, wide (sales + share) |
| `dashboard/powerbi/data/DimCountry.csv` | 10 | country / aggregate (panel) |
| `dashboard/powerbi/data/DimCountry_Full.csv` | 64 | country / aggregate (all OWID entities) |
| `dashboard/powerbi/data/DimYear.csv` | 16 | year, 2010–2025, with phase |
| `dashboard/powerbi/data/DimIndicator.csv` | 3 | indicator |
| `dashboard/powerbi/data/FactCountryYear.csv` | 159 | country × year (panel) |
| `dashboard/powerbi/data/FactIndicator.csv` | 318 | country × year × indicator (panel) |
| `dashboard/powerbi/data/FactCountryYear_Full.csv` | 823 | country × year (all OWID sales rows) |
| `dashboard/powerbi/data/FactIndicator_Full.csv` | 1,699 | country × year × indicator (823 + 817 + 59) |

Total fact rows: 159 + 318 + 823 + 1,699 = **2,999**.

## Coverage gaps (real OWID gaps, kept as missing — never filled)

- Denmark's sales series starts 2011; Denmark 2010 is the only missing
  panel cell.
- Three entities have gaps inside their series: Indonesia is missing
  2012 and 2014–2016, Russia 2013–2014, Vietnam 2019–2020. Their
  year-on-year growth is null in the first year after each gap (see
  above), and their cumulative sales simply skip the missing years.
- 6 sales rows have no share row (Bulgaria 2020, Lithuania 2018, Rest
  of World 2013/2015/2019/2022): no implied total market, no YoY
  growth, no indicator-2 row for them.
- The cross-section (indicator 3) covers only the 59 countries that
  have both a 2022 EV share and GDP per capita in the paper's
  regression sample. 62 entities have a 2022 share row; the 3 without
  a GDP-per-capita row are the aggregates Europe, European Union (27)
  and World, which have no GDP per capita in the OWID CO2 dataset.

## Known rounding notes (documented, not hidden)

- `FactCountryYear` / `FactCountryYear_Full` store the EV share to
  4 dp, so Brazil 2010 reads 0.0003% there while the OWID source file
  has 0.00035%. The 22 affected rows are all shares below 0.001% in
  the full table; no panel country and no cited number is affected.
- The implied total market is computed from the rounded share, so it
  can differ from sales ÷ raw share by up to a few hundred cars on
  the smallest shares; for Germany the cited markets are exact
  (2022: 2,677,419; 2024: 2,850,000).
- The 59 GDP-per-capita values cannot be represented to full precision
  in float64 (1 ULP ≈ 0.000004–0.000008 at that magnitude); the
  committed values are the nearest floats to the full-precision
  decimals. Reading `outputs/regression_2022.csv` with pandas' default
  C parser shifts 12 of the 59 values by 1 ULP (e.g. Brazil:
  15156.042521989499 becomes 15156.0425219895), so the pipeline reads
  that column with Python's `float()` (a `converters=` argument) and
  reproduces the committed text byte-for-byte. The numeric difference
  is 1 ULP and affects no cited number (the paper cites GDP per capita
  rounded to whole dollars, e.g. Nepal $3,229).
- `FactIndicator_Full` indicator 2 is the raw share while the wide
  tables carry the rounded share (see "Known quirk" above) — a
  difference of at most 0.00005 pp, only on the 22 smallest shares.

## What this pipeline is not

There is no scheduled job, no incremental load and no data warehouse
here: the sources are static OWID downloads, and a full rebuild from
the raw files takes seconds. This script rebuilds the paper extract
and the star-schema CSVs only — it does not rebuild `ev.db`
(`src/build_db.py`), `outputs/results.json` (`src/analysis.py`), the
figures (`src/figures.py`) or the web dashboard (`dashboard/`).
`outputs/regression_2022.csv` is an input to this pipeline, not an
output: run `src/analysis.py` first if it is missing. If the OWID
files are re-downloaded in a later vintage, re-run the pipeline and
check `etl_pipeline.py --validate-only` — the validation step exists
precisely to catch silent source revisions (a new vintage will change
values, and the check will say so rather than silently passing).
