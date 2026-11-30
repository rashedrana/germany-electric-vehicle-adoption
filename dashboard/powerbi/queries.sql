-- ============================================================================
-- queries.sql -- Business-question SQL for the Germany EV Adoption
-- dashboard (powerbi/QUESTIONS.md, Q1-Q19)
--
-- Dataset: Our World in Data (based on the IEA Global EV Outlook), accessed
-- November 2026. Star schema, one CSV per table in powerbi/data/ :
--   FactCountryYear       (country x year: the 10-country peer panel
--                          2010-2025, 159 rows; Denmark enters in 2011, so
--                          160 cells minus 1)
--   FactIndicator         (country x year x indicator: the panel long
--                          table, 318 rows, 2 indicators)
--   FactCountryYear_Full  (country x year: all 64 entities in the OWID
--                          extract, 2010-2025, 823 rows)
--   FactIndicator_Full    (country x year x indicator: all 64 entities,
--                          1,699 rows: EV sales 823 + EV share 817 +
--                          GDP per capita 2022, 59)
--   DimCountry            (10 panel countries, CountryKey 21 for Germany --
--                          keys are shared with DimCountry_Full)
--   DimCountry_Full       (64 countries and aggregates, keys alphabetical
--                          by country name: Australia AUS = 1 ...
--                          World OWID_WRL = 64; Rest of World has no ISO
--                          code, so its ISO_Code is empty)
--   DimYear               (2010-2025, with the paper's phase band:
--                          Take-off 2010-19, Boom 2020-22, Subsidy shock
--                          2023-24, Rebound 2025)
--   DimIndicator          (3 indicators: EV sales, EV share, GDP per
--                          capita 2022)
--
-- PORTABILITY: standard SQL only, runs unchanged in DuckDB and SQLite.
--   * Every numeric CSV column is wrapped in CAST(... AS REAL). SQLite
--     .import stores CSV values as TEXT, DuckDB read_csv_auto infers
--     DOUBLE, and the CAST is a no-op there, so the same file works in
--     both engines. YearKey is compared as CAST(... AS INTEGER) for the
--     same reason.
--   * No engine-only functions are used (no log, no pow, no corr, no
--     median, no DuckDB-only or SQLite-only helpers). RANK, NTILE, CTEs,
--     CASE pivots and UNION ALL are standard SQL. CAGRs and the
--     cross-country regression slope/R-squared are therefore NOT computed
--     here: they are stated in sql_results.md and were checked in Python
--     (hidden_files/ev-verify.py, 155/155 checks pass).
--   * Missing values are empty strings in the CSVs, so CAST('' AS REAL)
--     is 0.0 in SQLite. Every query that ranks or averages a share
--     therefore filters with EVShare_Pct <> '' first, so a missing value
--     is never read as zero. (Six entity-years carry sales without a
--     published share, so no implied market can be computed for them;
--     Denmark has no 2010 row at all.)
--
-- LOADING THE CSVs
--   DuckDB (from the repo root):
--     CREATE TABLE FactCountryYear AS
--       SELECT * FROM read_csv_auto('dashboard/powerbi/data/FactCountryYear.csv');
--     ... and the same for FactIndicator, FactCountryYear_Full,
--     FactIndicator_Full, DimCountry, DimCountry_Full, DimYear and
--     DimIndicator.
--   SQLite (sqlite3 CLI, from the repo root):
--     .mode csv
--     .import --skip 1 dashboard/powerbi/data/FactCountryYear.csv FactCountryYear
--     ... and the same for the other seven files. (Without --skip 1 the
--     header row is imported as data, so delete it afterwards.)
--
-- VERIFIED NUMBERS: every expected value is stated in a comment above its
-- query and comes from powerbi/QUESTIONS.md or outputs/results.json. The
-- results were run against the CSVs in SQLite and recorded in
-- powerbi/sql_results.md.
--
-- NOTE ON THE MODEL DIAGRAM: model_diagram.md says FactIndicator_Full
-- holds "EV sales (822 rows) + EV share (816)" -- the files hold 823 and
-- 817 (the 823 wide rows and their 817 non-missing shares); the 1,699
-- total in the same paragraph is right. The queries below use the files
-- as they are.
-- ============================================================================


-- Q1 -- Germany EV sales and EV share of new cars, 2010-2025 (the KPI-card
-- series behind the line chart).
-- Expected (QUESTIONS.md Q1, Q3): sales 140 in 2010 -> 860,000 in 2025
-- (6,143x); share 0.005% -> 30.0%; cumulative 4,341,480.
SELECT
    CAST(f.YearKey AS INTEGER) AS year,
    CAST(f.EVSales AS INTEGER) AS ev_sales,
    CAST(f.EVShare_Pct AS REAL) AS ev_share_pct,
    CAST(f.CumulativeEVSales AS INTEGER) AS cumulative_ev_sales
FROM FactCountryYear AS f
WHERE f.CountryKey = 21
ORDER BY CAST(f.YearKey AS INTEGER);


-- Q2 -- Germany's 15-million-by-2030 fleet target: cumulative sales to
-- 2025, share of target, remaining gap, required sales per year 2026-2030
-- and the multiple of the 2025 pace.
-- Expected (QUESTIONS.md Q2, Q18): 4,341,480 by end-2025 = 28.9% of the
-- target; gap 10,658,520; 2,131,704 sales per year, 2.48x the 2025 pace.
-- At a flat 2025 pace Germany reaches only 8,641,480 by 2030.
SELECT
    CAST(SUM(CAST(EVSales AS REAL)) AS INTEGER) AS cumulative_sales_2010_2025,
    ROUND(100.0 * SUM(CAST(EVSales AS REAL)) / 15000000.0, 1) AS pct_of_15m_target,
    CAST(15000000 - SUM(CAST(EVSales AS REAL)) AS INTEGER) AS gap_to_target,
    CAST(ROUND((15000000 - SUM(CAST(EVSales AS REAL))) / 5.0, 0) AS INTEGER)
        AS required_sales_per_year_2026_2030,
    ROUND(((15000000 - SUM(CAST(EVSales AS REAL))) / 5.0)
        / (SELECT CAST(EVSales AS REAL) FROM FactCountryYear
           WHERE CountryKey = 21 AND CAST(YearKey AS INTEGER) = 2025), 2)
        AS multiple_of_2025_sales,
    CAST(SUM(CAST(EVSales AS REAL)) + 5 * (SELECT CAST(EVSales AS REAL)
        FROM FactCountryYear
        WHERE CountryKey = 21 AND CAST(YearKey AS INTEGER) = 2025) AS INTEGER)
        AS fleet_2030_at_flat_2025_pace
FROM FactCountryYear
WHERE CountryKey = 21;


-- Q4 -- EV share of new cars by panel country, 2025 (clustered column
-- chart), ranked highest first.
-- Expected (QUESTIONS.md Q4): Norway 97.0%, Denmark 71.0%, Sweden 61.0%,
-- Netherlands 58.0%, China 53.0%, United Kingdom 35.0%, Germany 30.0%,
-- European Union (27) 27.0%, France 26.0%, United States 10.0%.
-- Germany sits mid-pack: ahead of the EU average, far behind the Nordics.
SELECT
    RANK() OVER (ORDER BY CAST(f.EVShare_Pct AS REAL) DESC) AS rank,
    c.Country AS country,
    CAST(f.EVShare_Pct AS REAL) AS ev_share_pct_2025,
    CAST(f.EVSales AS INTEGER) AS ev_sales_2025
FROM FactCountryYear AS f
JOIN DimCountry AS c
    ON c.CountryKey = f.CountryKey
WHERE CAST(f.YearKey AS INTEGER) = 2025
  AND f.EVShare_Pct <> ''
ORDER BY rank;


-- Q5 -- Waterfall sub-period deltas in German EV sales (annual sales).
-- Expected (QUESTIONS.md Q5): 2010->2019 +107,860 (the long take-off) ·
-- 2019->2022 +722,000 (the subsidy boom) · 2022->2024 -260,000 (the
-- subsidy shock) · 2024->2025 +290,000 (the rebound). Net 2010->2025:
-- +859,860.
WITH v AS (
    SELECT
        CAST(YearKey AS INTEGER) AS y,
        CAST(EVSales AS REAL) AS sales
    FROM FactCountryYear
    WHERE CountryKey = 21
      AND CAST(YearKey AS INTEGER) IN (2010, 2019, 2022, 2024, 2025)
)
SELECT
    CAST((SELECT sales FROM v WHERE y = 2019) - (SELECT sales FROM v WHERE y = 2010) AS INTEGER)
        AS delta_2010_2019,
    CAST((SELECT sales FROM v WHERE y = 2022) - (SELECT sales FROM v WHERE y = 2019) AS INTEGER)
        AS delta_2019_2022,
    CAST((SELECT sales FROM v WHERE y = 2024) - (SELECT sales FROM v WHERE y = 2022) AS INTEGER)
        AS delta_2022_2024,
    CAST((SELECT sales FROM v WHERE y = 2025) - (SELECT sales FROM v WHERE y = 2024) AS INTEGER)
        AS delta_2024_2025,
    CAST((SELECT sales FROM v WHERE y = 2025) - (SELECT sales FROM v WHERE y = 2010) AS INTEGER)
        AS net_2010_2025;


-- Q6 -- EV-share change in percentage points, 2022 -> 2024, panel
-- countries sorted (bar chart of the subsidy shock).
-- Expected (QUESTIONS.md Q6): a German story. Germany lost -11.0 pp
-- (31% -> 20%) while every peer gained or held: China +19.0 pp, Denmark
-- +18.0, Netherlands +13.0, United Kingdom +5.0, France +4.0, Sweden
-- +4.0, Norway +3.0, United States +2.3, EU27 0.0. Germany is the only
-- panel country whose share fell.
SELECT
    c.Country AS country,
    ROUND(CAST(a.EVShare_Pct AS REAL), 1) AS share_2022_pct,
    ROUND(CAST(b.EVShare_Pct AS REAL), 1) AS share_2024_pct,
    ROUND(CAST(b.EVShare_Pct AS REAL) - CAST(a.EVShare_Pct AS REAL), 1)
        AS change_pp
FROM DimCountry AS c
JOIN FactCountryYear AS a
    ON a.CountryKey = c.CountryKey AND CAST(a.YearKey AS INTEGER) = 2022
JOIN FactCountryYear AS b
    ON b.CountryKey = c.CountryKey AND CAST(b.YearKey AS INTEGER) = 2024
WHERE a.EVShare_Pct <> ''
  AND b.EVShare_Pct <> ''
ORDER BY change_pp;


-- Q7 -- The whole car market: implied total market (sales / share) for
-- Germany, 2022 vs 2024, and the EV / non-EV split (stacked column).
-- Expected (QUESTIONS.md Q7, Q14): the market grew. Implied total sales
-- rose from 2,677,419 (2022) to 2,850,000 (2024), +6.4%, while EV sales
-- fell from 830,000 to 570,000 and non-EV sales jumped from 1,847,419 to
-- 2,280,000. The decomposition of the sales decline: -31.3% = share
-- -35.5% (relative) x market +6.4%.
SELECT
    CAST(f.YearKey AS INTEGER) AS year,
    CAST(f.EVSales AS INTEGER) AS ev_sales,
    CAST(f.ImpliedTotalMarket AS INTEGER) AS implied_total_market,
    CAST(CAST(f.ImpliedTotalMarket AS REAL) - CAST(f.EVSales AS REAL) AS INTEGER)
        AS non_ev_sales,
    ROUND(CAST(f.EVShare_Pct AS REAL), 1) AS ev_share_pct
FROM FactCountryYear AS f
WHERE f.CountryKey = 21
  AND CAST(f.YearKey AS INTEGER) IN (2022, 2024)
ORDER BY CAST(f.YearKey AS INTEGER);


-- Q8 -- How young is Germany's EV fleet? Share of all-time cumulative
-- sales sold in 2023-2025, and the pre-2020 fleet (area chart).
-- Expected (QUESTIONS.md Q8): 49.1% of every EV ever sold in Germany was
-- sold in 2023-2025 alone (2,130,000 of 4,341,480); the pre-2020 fleet
-- is just 301,480 cars (6.9%).
SELECT
    CAST(SUM(CASE WHEN CAST(YearKey AS INTEGER) BETWEEN 2023 AND 2025
        THEN CAST(EVSales AS REAL) ELSE 0 END) AS INTEGER) AS sales_2023_2025,
    ROUND(100.0 * SUM(CASE WHEN CAST(YearKey AS INTEGER) BETWEEN 2023 AND 2025
        THEN CAST(EVSales AS REAL) ELSE 0 END)
        / SUM(CAST(EVSales AS REAL)), 1) AS pct_of_all_time_fleet,
    CAST(SUM(CASE WHEN CAST(YearKey AS INTEGER) < 2020
        THEN CAST(EVSales AS REAL) ELSE 0 END) AS INTEGER) AS sales_before_2020,
    ROUND(100.0 * SUM(CASE WHEN CAST(YearKey AS INTEGER) < 2020
        THEN CAST(EVSales AS REAL) ELSE 0 END)
        / SUM(CAST(EVSales AS REAL)), 1) AS pct_before_2020,
    CAST(SUM(CAST(EVSales AS REAL)) AS INTEGER) AS cumulative_sales_2010_2025
FROM FactCountryYear
WHERE CountryKey = 21;


-- Q10 / Q11 -- The world in 2025: highest EV shares and largest EV
-- markets among real countries (filled map / treemap), from the full
-- dataset. Aggregates (World, Europe, EU27, Rest of World) are excluded.
-- Expected (QUESTIONS.md Q10, Q11): Norway 97.0%, Denmark 71.0%, Nepal
-- 68.0%, Iceland 62.0%, Sweden 61.0% and the Netherlands 58.0% top the
-- map; Germany's 30.0% ranks #19 of the 59 countries with 2025 data.
-- By volume China dominates with 13,300,000 of the world's 21,200,000
-- EVs, ahead of the United States 1,530,000 and Germany 860,000 (#3).
SELECT
    RANK() OVER (ORDER BY CAST(f.EVShare_Pct AS REAL) DESC) AS rank_by_share,
    c.Country AS country,
    CAST(f.EVShare_Pct AS REAL) AS ev_share_pct_2025,
    CAST(f.EVSales AS INTEGER) AS ev_sales_2025
FROM FactCountryYear_Full AS f
JOIN DimCountry_Full AS c
    ON c.CountryKey = f.CountryKey
WHERE CAST(f.YearKey AS INTEGER) = 2025
  AND c.EntityType = 'Country'
  AND f.EVShare_Pct <> ''
ORDER BY rank_by_share
LIMIT 10;


-- Q11 (continued) -- Largest EV markets in 2025 by volume, and each
-- country's share of world EV sales (donut chart).
-- Expected (QUESTIONS.md Q11, Q13): China 13,300,000 (62.7% of the
-- world's 21,200,000), United States 1,530,000 (7.2%), Germany 860,000
-- (4.1%), United Kingdom 700,000 (3.3%), France 450,000 (2.1%), rest of
-- the world 20.6%.
SELECT
    RANK() OVER (ORDER BY CAST(f.EVSales AS REAL) DESC) AS rank_by_sales,
    c.Country AS country,
    CAST(f.EVSales AS INTEGER) AS ev_sales_2025,
    ROUND(100.0 * CAST(f.EVSales AS REAL) / 21200000.0, 1)
        AS pct_of_world_ev_sales
FROM FactCountryYear_Full AS f
JOIN DimCountry_Full AS c
    ON c.CountryKey = f.CountryKey
WHERE CAST(f.YearKey AS INTEGER) = 2025
  AND c.EntityType = 'Country'
  AND f.EVSales <> ''
ORDER BY rank_by_sales
LIMIT 5;


-- Q12 -- Germany's rank by EV sales volume among countries, by year
-- (ribbon chart). Ranks are computed over real countries only.
-- Expected (QUESTIONS.md Q12): #8 in 2010 (140 cars) -> #7 in 2015 ->
-- #2 in 2020 (390,000, behind only China) -> #3 in 2022 -> #3 in 2025.
-- Germany has been a top-3 EV market by volume since 2022 even while
-- its share ranking slid from #7 (2022) to #19 (2025).
SELECT
    CAST(year AS INTEGER) AS year,
    germany_sales_rank
FROM (
    SELECT
        CAST(f.YearKey AS INTEGER) AS year,
        c.ISO_Code AS iso,
        RANK() OVER (
            PARTITION BY CAST(f.YearKey AS INTEGER)
            ORDER BY CAST(f.EVSales AS REAL) DESC
        ) AS germany_sales_rank
    FROM FactCountryYear_Full AS f
    JOIN DimCountry_Full AS c
        ON c.CountryKey = f.CountryKey
    WHERE c.EntityType = 'Country'
      AND CAST(f.YearKey AS INTEGER) IN (2010, 2015, 2020, 2022, 2025)
) AS ranked
WHERE iso = 'DEU'
ORDER BY year;


-- Q14 -- Phase means for Germany (matrix): average EV share and average
-- annual EV sales per phase (Take-off 2010-19, Boom 2020-22, Subsidy
-- shock 2023-24, Rebound 2025).
-- Expected (QUESTIONS.md Q14): average EV share 0.9% (2010-19) -> 23.7%
-- (2020-22) -> 22.0% (2023-24) -> 30.0% (2025); sales CAGR +109.3%/yr
-- -> +97.3%/yr -> -17.1%/yr -> +50.9% (CAGRs checked in Python, see the
-- header note: the boom CAGR is measured from the 2019 base, the end of
-- the take-off phase).
SELECT
    y.Phase AS phase,
    COUNT(*) AS n_years,
    ROUND(AVG(CAST(f.EVShare_Pct AS REAL)), 1) AS mean_share_pct,
    CAST(ROUND(AVG(CAST(f.EVSales AS REAL)), 0) AS INTEGER) AS mean_annual_sales,
    CAST(SUM(CAST(f.EVSales AS REAL)) AS INTEGER) AS total_sales_in_phase
FROM FactCountryYear AS f
JOIN DimYear AS y
    ON y.YearKey = f.YearKey
WHERE f.CountryKey = 21
  AND f.EVShare_Pct <> ''
GROUP BY y.Phase
ORDER BY MIN(CAST(f.YearKey AS INTEGER));


-- Q15 -- Slope chart: EV-share gain 2015 -> 2025, panel countries,
-- sorted by gain (percentage points).
-- Expected (QUESTIONS.md Q15): Norway gained the most (+75.0 pp), then
-- Denmark +68.7 pp, Sweden +58.6 pp, Netherlands +54.5 pp and China
-- +51.9 pp. Germany rose 0.73% -> 30.0% (+29.3 pp, a 41x relative
-- increase); the United States gained the least (+9.3 pp). In 2015 nine
-- of the ten peers sat at or below 3.5%; by 2025 five peers were at 50%
-- or more.
SELECT
    c.Country AS country,
    ROUND(CAST(a.EVShare_Pct AS REAL), 2) AS share_2015_pct,
    ROUND(CAST(b.EVShare_Pct AS REAL), 1) AS share_2025_pct,
    ROUND(CAST(b.EVShare_Pct AS REAL) - CAST(a.EVShare_Pct AS REAL), 1)
        AS gain_pp,
    ROUND(CAST(b.EVShare_Pct AS REAL) / CAST(a.EVShare_Pct AS REAL), 1)
        AS relative_increase_x
FROM DimCountry AS c
JOIN FactCountryYear AS a
    ON a.CountryKey = c.CountryKey AND CAST(a.YearKey AS INTEGER) = 2015
JOIN FactCountryYear AS b
    ON b.CountryKey = c.CountryKey AND CAST(b.YearKey AS INTEGER) = 2025
WHERE a.EVShare_Pct <> ''
  AND b.EVShare_Pct <> ''
ORDER BY gain_pp DESC;


-- Q16 -- Heatmap: the tipping year per panel country -- the first year
-- EV share reached 10%, and the first year it reached 50%.
-- Expected (QUESTIONS.md Q16): the tipping year clusters on 2020
-- (Germany, France, the United Kingdom, Denmark and the EU27 all first
-- crossed 10% that year; Norway 2014, the Netherlands 2016 and Sweden
-- 2019 were earlier; the United States only in 2024). Norway crossed
-- 50% first, in 2019, followed by Sweden (2022), Denmark (2024) and
-- the Netherlands and China (2025). The panel median share rose from
-- 1.2% (2015) to 44.0% (2025).
SELECT
    c.Country AS country,
    MIN(CASE WHEN CAST(f.EVShare_Pct AS REAL) >= 10
        THEN CAST(f.YearKey AS INTEGER) END) AS first_year_at_10pct,
    MIN(CASE WHEN CAST(f.EVShare_Pct AS REAL) >= 50
        THEN CAST(f.YearKey AS INTEGER) END) AS first_year_at_50pct
FROM DimCountry AS c
JOIN FactCountryYear AS f
    ON f.CountryKey = c.CountryKey
WHERE f.EVShare_Pct <> ''
GROUP BY c.Country
ORDER BY first_year_at_10pct, country;


-- Q9 (continued) -- Cross-section 2022 by share band: how many of the
-- 59 regression-sample countries sit in each EV-share band? (The
-- regression itself -- EV share on the natural log of GDP per capita,
-- slope +10.63 pp per log unit, intercept -94.44, R-squared 0.189,
-- p = 0.0006, n = 59 -- needs a logarithm, so it is NOT computed here;
-- it was checked in Python, hidden_files/ev-verify.py. The band counts
-- below tell the same story without a logarithm: most countries were
-- still below 10% in 2022, and only a handful were past 25%.)
SELECT
    CASE
        WHEN CAST(f.EVShare_Pct AS REAL) < 10 THEN 'under 10%'
        WHEN CAST(f.EVShare_Pct AS REAL) < 25 THEN '10-25%'
        WHEN CAST(f.EVShare_Pct AS REAL) < 50 THEN '25-50%'
        ELSE '50% or more'
    END AS share_band_2022,
    COUNT(*) AS n_countries
FROM FactCountryYear_Full AS f
JOIN DimCountry_Full AS c
    ON c.CountryKey = f.CountryKey
WHERE CAST(f.YearKey AS INTEGER) = 2022
  AND c.EntityType = 'Country'
  AND f.EVShare_Pct <> ''
GROUP BY share_band_2022
ORDER BY MIN(CAST(f.EVShare_Pct AS REAL));


-- Q19 -- Europe 2025, top 10: EV share among the 31 tile-map countries
-- (ISO codes below), ranked highest first.
-- The 31 tile-map ISOs: ISL NOR SWE FIN GBR DNK EST IRL NLD DEU POL LVA
-- BEL CZE LTU FRA LUX CHE AUT SVK PRT ESP ITA SVN HUN ROU HRV BGR TUR
-- GRC CYP. All 31 are present in the full dataset with 2025 data.
-- Expected (QUESTIONS.md Q19): Norway 97.0% tops Europe, then Denmark
-- 71.0%, Iceland 62.0%, Sweden 61.0%, the Netherlands 58.0% and Finland
-- 57.0% -- all six countries above 50% are northern. Germany's 30.0%
-- ranks #14 of the 31 European countries in the panel, above the
-- European median of 22.0%; 15 of the 31 countries are at 25% or more.
-- The bottom of the map is south-eastern: Croatia 5.4%, Romania 5.6%,
-- Bulgaria 6.0% and Slovakia 9.1%.
SELECT
    RANK() OVER (ORDER BY CAST(f.EVShare_Pct AS REAL) DESC) AS rank,
    c.Country AS country,
    c.ISO_Code AS iso,
    CAST(f.EVShare_Pct AS REAL) AS ev_share_pct_2025
FROM FactCountryYear_Full AS f
JOIN DimCountry_Full AS c
    ON c.CountryKey = f.CountryKey
WHERE CAST(f.YearKey AS INTEGER) = 2025
  AND c.ISO_Code IN (
      'ISL', 'NOR', 'SWE', 'FIN', 'GBR', 'DNK', 'EST', 'IRL', 'NLD',
      'DEU', 'POL', 'LVA', 'BEL', 'CZE', 'LTU', 'FRA', 'LUX', 'CHE',
      'AUT', 'SVK', 'PRT', 'ESP', 'ITA', 'SVN', 'HUN', 'ROU', 'HRV',
      'BGR', 'TUR', 'GRC', 'CYP'
  )
  AND f.EVShare_Pct <> ''
ORDER BY rank
LIMIT 10;
