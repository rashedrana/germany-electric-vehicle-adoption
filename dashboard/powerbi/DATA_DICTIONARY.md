# Data Dictionary — Germany EV Adoption (Power BI model)

Star-schema tables in `dashboard/powerbi/data/`. Two sizes of each fact
and country table exist: the 10-country panel (2010–2025) and the full
dataset (`*_Full.csv`, 64 entities from the OWID electric-car files).
`FactCountryYear` / `FactCountryYear_Full` store the EV share rounded
to 4 dp, year-on-year growth to 1 dp and the implied total market to
whole cars; `FactIndicator` / `FactIndicator_Full` keep `Value` at the
source precision (sales as whole cars, share as published, GDP per
capita at full precision). See `PIPELINE.md` for how every file is
built and validated, and `src/etl_pipeline.py` for the builder.

Source: Our World in Data, CC BY, compiled from the IEA Global EV
Outlook (electric-car sales and share) and the World Bank (GDP per
capita in the OWID CO2 dataset), accessed November 2026.

Note: `dashboard/powerbi/model_diagram.md` says `FactIndicator_Full`
holds "EV sales (822 rows) + EV share (816)" — the files actually hold
823 sales rows and 817 share rows (1,699 rows in total, which the
diagram states correctly). The counts in this dictionary are the
verified ones.

## Model

```
DimCountry (CountryKey) ──> FactCountryYear     <── DimYear (YearKey)
DimCountry (CountryKey) ──> FactIndicator       <── DimYear (YearKey)
DimIndicator (IndicatorKey) ──> FactIndicator
DimCountry_Full (CountryKey) ──> FactCountryYear_Full <── DimYear (YearKey)
DimCountry_Full (CountryKey) ──> FactIndicator_Full   <── DimYear (YearKey)
DimIndicator (IndicatorKey) ──> FactIndicator_Full
```

## DimCountry / DimCountry_Full — country dimension

| Column | Type | Description |
|---|---|---|
| CountryKey | integer, PK | Surrogate key. Both files: the 64 entities of the sales file sorted by country name (Australia = 1 … World = 64; Germany = 21). The panel file keeps the same keys for its 10 entities. |
| Country | text | Country / aggregate name as in the OWID files (e.g. "European Union (27)", "Rest of World"). |
| ISO_Code | text | ISO 3166-1 alpha-3 code (e.g. DEU). OWID aggregates use codes starting with `OWID_` (OWID_EU27, OWID_EUR, OWID_WRL). "Rest of World" has no ISO code, so its `ISO_Code` is empty. |
| EntityType | text | "Country" (60 entities) or "Aggregate" (4: Europe, European Union (27), Rest of World, World). |

Rows: 10 (panel) / 64 (full).

## DimYear — year dimension

| Column | Type | Description |
|---|---|---|
| YearKey | integer, PK | The year itself (2010–2025). |
| Year | integer | Calendar year. |
| Phase | text | The paper's phases: Take-off 2010–2019 (10 years), Boom 2020–2022 (3), Subsidy shock 2023–2024 (2), Rebound 2025 (1). |

Rows: 16.

## DimIndicator — indicator dimension

| Column | Type | Description |
|---|---|---|
| IndicatorKey | integer, PK | 1–3 (see table below). |
| Indicator | text | Indicator name. |
| IndicatorCode | text | Short code (`EV_SALES`, `EV_SHARE`, `GDPPC_2022`). |
| Category | text | Adoption · Context. |
| Unit | text | Unit of `Value` in the fact tables. |

Rows: 3.

| Key | Indicator | Code | Category | Unit |
|---|---|---|---|---|
| 1 | Electric cars sold (BEV + PHEV) | EV_SALES | Adoption | cars |
| 2 | Share of new cars that are electric | EV_SHARE | Adoption | % of new cars |
| 3 | GDP per capita (2011 int-$), 2022 cross-section | GDPPC_2022 | Context | 2011 int-$ |

Keys 1–2 are the two OWID electric-car series (BEV + PHEV). Key 3
exists only in the 2022 cross-section, so it appears only in
`FactIndicator_Full`.

## FactCountryYear — country-year indicators (panel)

Grain: one row per country × year, 2010–2025 (10 × 16 = 160 cells
minus Denmark 2010 = 159 rows). No value is filled: the only missing
panel cell is Denmark 2010, which has no sales row in the source.

| Column | Type | Source / derivation | Notes |
|---|---|---|---|
| CountryKey | integer, FK → DimCountry | Panel key | Germany = 21, France = 20, UK = 60, Netherlands = 39, Denmark = 15, Norway = 41, China = 9, USA = 61, Sweden = 55, European Union (27) = 18. |
| YearKey | integer, FK → DimYear | Year | 2010–2025. |
| EVSales | integer, cars | OWID "Electric cars sold" | Germany 2010: 140, 2025: 860,000. |
| EVShare_Pct | float, % of new cars, 4 dp | OWID "Share of new cars that are electric", rounded to 4 dp | Germany 2010: 0.0049, 2025: 30.0. Complete in the panel (no missing shares). |
| CumulativeEVSales | float, cars | Running sum of EVSales per country over its available years | Germany 2025: 4,341,480.0 (28.9% of the 15 million fleet target). |
| ImpliedTotalMarket | integer, cars | round(EVSales ÷ (EVShare_Pct ÷ 100)), computed from the rounded share | Germany 2022: 2,677,419; 2024: 2,850,000; 2025: 2,866,667. |
| YoYGrowth_Pct | float, %, 1 dp | round((EVSales ÷ previous-calendar-year EVSales − 1) × 100, 1); null when the previous calendar year is missing | Germany 2020: +261.1 (the boom year), 2024: −18.6, 2025: +50.9. Null only for each country's first year (Denmark 2011, the rest 2010). |

Rows: 159.

## FactIndicator — indicator values, long form (panel)

Grain: one row per country × year × indicator. Built from
`FactCountryYear`, so its indicator 2 is the rounded share.

| Column | Type | Description |
|---|---|---|
| CountryKey | integer, FK → DimCountry | Country (panel key). |
| YearKey | integer, FK → DimYear | Year. |
| IndicatorKey | integer, FK → DimIndicator | Indicator (keys 1–2 only — key 3 is cross-section only). |
| Value | float | Indicator value, in the unit of `DimIndicator[Unit]`. Sales are whole cars (e.g. 1440.0), shares are the rounded 4 dp values. |

Rows: 318 (159 per indicator key).

## FactCountryYear_Full — all OWID sales rows

Grain: one row per sales row in `data/ev-sales.csv` (64 entities ×
2010–2025 where a row exists = 823 rows).

| Column | Type | Source / derivation | Notes |
|---|---|---|---|
| CountryKey | integer, FK → DimCountry_Full | Full-dimension key (entity name order) | Australia = 1 … World = 64. |
| YearKey | integer, FK → DimYear | Year | 2010–2025. |
| EVSales | integer, cars | OWID "Electric cars sold" | World 2025: 21,200,000. |
| EVShare_Pct | float, % of new cars, 4 dp | OWID share, rounded to 4 dp | Empty in 6 rows: Bulgaria 2020, Lithuania 2018, Rest of World 2013/2015/2019/2022. The 22 sub-0.001% shares differ from the raw source (e.g. Brazil 2010: 0.00035 → 0.0003) — see PIPELINE.md. |
| CumulativeEVSales | float, cars | Running sum of EVSales per entity | Skips missing years (Indonesia, Russia, Vietnam have gaps). |
| ImpliedTotalMarket | float, cars | round(EVSales ÷ (rounded EVShare_Pct ÷ 100)) | Stored as a float because 6 rows have no share (e.g. "803279.0"). Empty in the same 6 rows as the share. |
| YoYGrowth_Pct | float, %, 1 dp | round((EVSales ÷ previous-calendar-year EVSales − 1) × 100, 1); null when the previous calendar year is missing | Empty in 68 rows: one per entity's first year (64) plus 4 after gap years (Indonesia 2013 and 2017, Russia 2015, Vietnam 2021). |

Rows: 823.

## FactIndicator_Full — indicator values, long form (full)

Grain: one row per country × year × indicator. Composition: 823 rows
for indicator 1 (sales), 817 for indicator 2 (share — the 6
sales-without-share rows have no row) and 59 for indicator 3 (GDP per
capita 2022).

| Column | Type | Description |
|---|---|---|
| CountryKey | integer, FK → DimCountry_Full | Country (full-dimension key). |
| YearKey | integer, FK → DimYear | Year (2010–2025 for indicators 1–2, always 2022 for indicator 3). |
| IndicatorKey | integer, FK → DimIndicator | Indicator (keys 1–3). |
| Value | float | Indicator value, in the unit of `DimIndicator[Unit]`. |

Rows: 1,699. Rows per indicator key: 1: 823 · 2: 817 · 3: 59.

**Known quirk — indicator 2 is the raw share here.** Unlike the
wide tables and the panel long table, which store the share rounded
to 4 dp, `FactIndicator_Full` indicator 2 stores the raw OWID share
(all 817 rows match the source file; only 795 match the rounded
value). The original build evidently built this table from the source
files while the wide tables round. The difference is at most 0.00005
pp and only on the 22 smallest shares; no panel country or cited
number is affected. The pipeline reproduces it exactly.

## Related files

| File | Contents |
|---|---|
| `data/analysis_subset.csv` | The 11 panel entities × 2010–2025 in OWID's wide format (the paper's working extract, 175 rows, full precision). |
| `data/ev-sales.csv` (823 rows), `data/ev-share.csv` (817 rows) | The raw OWID downloads (IEA Global EV Outlook via Our World in Data). |
| `data/owid-co2-data.csv` | The OWID CO2 dataset, used by `src/analysis.py` only for GDP per capita in the 2022 regression. |
| `ev.db` | SQLite database built from `data/analysis_subset.csv` + `data/owid-co2-data.csv` (`src/build_db.py`). |
| `sql/queries.sql` | SQL queries over `ev.db` (paper questions). |
| `dashboard/powerbi/queries.sql` | SQL queries answering the dashboard's business questions (QUESTIONS.md) over this star schema, with results in `dashboard/powerbi/sql_results.md`. |
| `outputs/results.json` | Headline statistics computed by `src/analysis.py` (all numbers in the paper/README come from here). |
| `outputs/germany_yearly.csv` | Germany's yearly series (sales, share, cumulative, total market, YoY). |
| `outputs/regression_2022.csv` | The 59-country 2022 cross-section (share + GDP per capita) behind indicator 3 and dashboard Q9. |
| `outputs/EV_KPI_Workbook.xlsx` | KPI workbook (KPIs, Germany yearly, Panel 2025, Phases, Cross-section 2022). |
| `notebooks/ev_key_numbers.ipynb` | Python notebook reproducing the key verified numbers. |
| `dashboard/powerbi/QUESTIONS.md` | The 19 business questions and their verified answers. |
| `dashboard/powerbi/DAX_measures.md` | DAX measures for the Power BI report. |
| `dashboard/powerbi/model_diagram.md` | Star-schema diagram and relationships (note: it misstates the FactIndicator_Full split as 822 + 816; the files hold 823 + 817). |
| `PIPELINE.md` | How every file above is built, validated and rebuilt. |
| `src/etl_pipeline.py` | The builder/validator for this star schema. |
