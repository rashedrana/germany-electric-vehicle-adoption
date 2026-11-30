# SQL results — Germany EV Adoption dashboard

Every query in `queries.sql`, run against the star-schema CSVs in
`powerbi/data/` with the repository Python (`sqlite3` module,
in-memory database, CSVs loaded as TEXT exactly as `sqlite3 .import`
loads them). Each query is followed by its real result table.
Expected values are from `QUESTIONS.md` and `outputs/results.json`;
verification notes sit under each table.

## 1. Q1 -- Germany EV sales and EV share of new cars, 2010-2025 (the KPI-card

```sql
SELECT
    CAST(f.YearKey AS INTEGER) AS year,
    CAST(f.EVSales AS INTEGER) AS ev_sales,
    CAST(f.EVShare_Pct AS REAL) AS ev_share_pct,
    CAST(f.CumulativeEVSales AS INTEGER) AS cumulative_ev_sales
FROM FactCountryYear AS f
WHERE f.CountryKey = 21
ORDER BY CAST(f.YearKey AS INTEGER);
```

| year | ev_sales | ev_share_pct | cumulative_ev_sales |
|------|----------|--------------|---------------------|
| 2010 | 140      | 0.0049       | 140                 |
| 2011 | 1640     | 0.052        | 1780                |
| 2012 | 3400     | 0.11         | 5180                |
| 2013 | 6800     | 0.23         | 11980               |
| 2014 | 13500    | 0.45         | 25480               |
| 2015 | 23000    | 0.73         | 48480               |
| 2016 | 24000    | 0.74         | 72480               |
| 2017 | 54000    | 1.6          | 126480              |
| 2018 | 67000    | 2            | 193480              |
| 2019 | 108000   | 3            | 301480              |
| 2020 | 390000   | 14           | 691480              |
| 2021 | 690000   | 26           | 1381480             |
| 2022 | 830000   | 31           | 2211480             |
| 2023 | 700000   | 24           | 2911480             |
| 2024 | 570000   | 20           | 3481480             |
| 2025 | 860000   | 30           | 4341480             |

*Matches QUESTIONS.md Q1/Q3 and results.json: sales 140 (2010) -> 860,000 (2025), share 0.005% -> 30.0%, cumulative 4,341,480. The 2020 jump (108,000 -> 390,000) and the 2023-24 dip (830,000 -> 700,000 -> 570,000) are visible in the series.*

## 2. Q2 -- Germany's 15-million-by-2030 fleet target: cumulative sales to

```sql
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
```

| cumulative_sales_2010_2025 | pct_of_15m_target | gap_to_target | required_sales_per_year_2026_2030 | multiple_of_2025_sales | fleet_2030_at_flat_2025_pace |
|----------------------------|-------------------|---------------|-----------------------------------|------------------------|------------------------------|
| 4341480                    | 28.9              | 10658520      | 2131704                           | 2.48                   | 8641480                      |

*Matches QUESTIONS.md Q2/Q18 and results.json: 4,341,480 = 28.9% of 15m; gap 10,658,520; 2,131,704 sales per year, 2.48x the 2025 pace; at a flat 2025 pace the fleet reaches only 8,641,480 by 2030.*

## 3. Q4 -- EV share of new cars by panel country, 2025 (clustered column

```sql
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
```

| rank | country             | ev_share_pct_2025 | ev_sales_2025 |
|------|---------------------|-------------------|---------------|
| 1    | Norway              | 97                | 172800        |
| 2    | Denmark             | 71                | 134700        |
| 3    | Sweden              | 61                | 173000        |
| 4    | Netherlands         | 58                | 228000        |
| 5    | China               | 53                | 13300000      |
| 6    | United Kingdom      | 35                | 700000        |
| 7    | Germany             | 30                | 860000        |
| 8    | European Union (27) | 27                | 2900000       |
| 9    | France              | 26                | 450000        |
| 10   | United States       | 10                | 1530000       |

*Matches QUESTIONS.md Q4 exactly: Norway 97.0%, Denmark 71.0%, Sweden 61.0%, Netherlands 58.0%, China 53.0%, United Kingdom 35.0%, Germany 30.0%, EU27 27.0%, France 26.0%, United States 10.0%.*

## 4. Q5 -- Waterfall sub-period deltas in German EV sales (annual sales).

```sql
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
```

| delta_2010_2019 | delta_2019_2022 | delta_2022_2024 | delta_2024_2025 | net_2010_2025 |
|-----------------|-----------------|-----------------|-----------------|---------------|
| 107860          | 722000          | -260000         | 290000          | 859860        |

*Matches QUESTIONS.md Q5 exactly: +107,860 / +722,000 / -260,000 / +290,000; net +859,860.*

## 5. Q6 -- EV-share change in percentage points, 2022 -> 2024, panel

```sql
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
```

| country             | share_2022_pct | share_2024_pct | change_pp |
|---------------------|----------------|----------------|-----------|
| Germany             | 31             | 20             | -11       |
| European Union (27) | 21             | 21             | 0         |
| United States       | 7.7            | 10             | 2.3       |
| Norway              | 89             | 92             | 3         |
| France              | 20             | 24             | 4         |
| Sweden              | 54             | 58             | 4         |
| United Kingdom      | 22             | 27             | 5         |
| Netherlands         | 35             | 48             | 13        |
| Denmark             | 38             | 56             | 18        |
| China               | 29             | 48             | 19        |

*Matches QUESTIONS.md Q6 exactly: Germany -11.0 pp, the only panel country whose share fell; China +19.0, Denmark +18.0, Netherlands +13.0, United Kingdom +5.0, France +4.0, Sweden +4.0, Norway +3.0, United States +2.3, EU27 0.0.*

## 6. Q7 -- The whole car market: implied total market (sales / share) for

```sql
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
```

| year | ev_sales | implied_total_market | non_ev_sales | ev_share_pct |
|------|----------|----------------------|--------------|--------------|
| 2022 | 830000   | 2677419              | 1847419      | 31           |
| 2024 | 570000   | 2850000              | 2280000      | 20           |

*Matches QUESTIONS.md Q7/Q14: total market 2,677,419 -> 2,850,000 (+6.4%); EV sales 830,000 -> 570,000 (-31.3%); non-EV 1,847,419 -> 2,280,000. The market grew while the EV share collapsed.*

## 7. Q8 -- How young is Germany's EV fleet? Share of all-time cumulative

```sql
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
```

| sales_2023_2025 | pct_of_all_time_fleet | sales_before_2020 | pct_before_2020 | cumulative_sales_2010_2025 |
|-----------------|-----------------------|-------------------|-----------------|----------------------------|
| 2130000         | 49.1                  | 301480            | 6.9             | 4341480                    |

*Matches QUESTIONS.md Q8: 2,130,000 of 4,341,480 (49.1%) sold in 2023-2025; pre-2020 fleet 301,480 (6.9%).*

## 8. Q10 / Q11 -- The world in 2025: highest EV shares and largest EV

```sql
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
```

| rank_by_share | country     | ev_share_pct_2025 | ev_sales_2025 |
|---------------|-------------|-------------------|---------------|
| 1             | Norway      | 97                | 172800        |
| 2             | Denmark     | 71                | 134700        |
| 3             | Nepal       | 68                | 13063         |
| 4             | Iceland     | 62                | 10200         |
| 5             | Sweden      | 61                | 173000        |
| 6             | Netherlands | 58                | 228000        |
| 7             | Finland     | 57                | 42000         |
| 8             | China       | 53                | 13300000      |
| 9             | Belgium     | 44                | 180000        |
| 10            | Vietnam     | 40                | 180077        |

*Matches QUESTIONS.md Q10/Q11: Norway 97.0%, Denmark 71.0%, Nepal 68.0%, Iceland 62.0%, Sweden 61.0%, Netherlands 58.0%, Finland 57.0%, China 53.0%, Belgium 44.0%, Vietnam 40.0%. Germany (30.0%) is #19 of the 59 countries with 2025 data (checked in Python, hidden_files/ev-verify.py).*

## 9. Q11 (continued) -- Largest EV markets in 2025 by volume, and each

```sql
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
```

| rank_by_sales | country        | ev_sales_2025 | pct_of_world_ev_sales |
|---------------|----------------|---------------|-----------------------|
| 1             | China          | 13300000      | 62.7                  |
| 2             | United States  | 1530000       | 7.2                   |
| 3             | Germany        | 860000        | 4.1                   |
| 4             | United Kingdom | 700000        | 3.3                   |
| 5             | France         | 450000        | 2.1                   |

*Matches QUESTIONS.md Q11/Q13: China 13,300,000 (62.7% of the world's 21,200,000), United States 1,530,000 (7.2%), Germany 860,000 (4.1%, #3 in the world by volume), United Kingdom 700,000 (3.3%), France 450,000 (2.1%).*

## 10. Q12 -- Germany's rank by EV sales volume among countries, by year

```sql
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
```

| year | germany_sales_rank |
|------|--------------------|
| 2010 | 8                  |
| 2015 | 7                  |
| 2020 | 2                  |
| 2022 | 3                  |
| 2025 | 3                  |

*Matches QUESTIONS.md Q12 exactly: #8 in 2010 -> #7 in 2015 -> #2 in 2020 -> #3 in 2022 -> #3 in 2025. (The share rank over the same years slid from #7 in 2022 to #19 in 2025; checked in Python.)*

## 11. Q14 -- Phase means for Germany (matrix): average EV share and average

```sql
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
```

| phase         | n_years | mean_share_pct | mean_annual_sales | total_sales_in_phase |
|---------------|---------|----------------|-------------------|----------------------|
| Take-off      | 10      | 0.9            | 30148             | 301480               |
| Boom          | 3       | 23.7           | 636667            | 1910000              |
| Subsidy shock | 2       | 22             | 635000            | 1270000              |
| Rebound       | 1       | 30             | 860000            | 860000               |

*Matches QUESTIONS.md Q14: mean shares 0.9% / 23.7% / 22.0% / 30.0%. Mean annual sales: 30,148 (take-off) / 636,667 (boom) / 635,000 (shock) / 860,000 (rebound). Phase sales CAGRs (+109.3% / +97.3% / -17.1% / +50.9%) are checked in Python (ev-verify.py); the boom CAGR is measured from the 2019 base.*

## 12. Q15 -- Slope chart: EV-share gain 2015 -> 2025, panel countries,

```sql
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
```

| country             | share_2015_pct | share_2025_pct | gain_pp | relative_increase_x |
|---------------------|----------------|----------------|---------|---------------------|
| Norway              | 22             | 97             | 75      | 4.4                 |
| Denmark             | 2.3            | 71             | 68.7    | 30.9                |
| Sweden              | 2.4            | 61             | 58.6    | 25.4                |
| Netherlands         | 3.5            | 58             | 54.5    | 16.6                |
| China               | 1.1            | 53             | 51.9    | 48.2                |
| United Kingdom      | 1.1            | 35             | 33.9    | 31.8                |
| Germany             | 0.73           | 30             | 29.3    | 41.1                |
| European Union (27) | 0.82           | 27             | 26.2    | 32.9                |
| France              | 1.2            | 26             | 24.8    | 21.7                |
| United States       | 0.7            | 10             | 9.3     | 14.3                |

*Matches QUESTIONS.md Q15 exactly: Norway +75.0 pp, Denmark +68.7, Sweden +58.6, Netherlands +54.5, China +51.9, United Kingdom +33.9, France +24.8, EU27 +26.2, Germany +29.3 (0.73% -> 30.0%, 41.1x), United States +9.3 (least).*

## 13. Q16 -- Heatmap: the tipping year per panel country -- the first year

```sql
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
```

| country             | first_year_at_10pct | first_year_at_50pct |
|---------------------|---------------------|---------------------|
| Norway              | 2014                | 2019                |
| Netherlands         | 2016                | 2025                |
| Sweden              | 2019                | 2022                |
| Denmark             | 2020                | 2024                |
| European Union (27) | 2020                |                     |
| France              | 2020                |                     |
| Germany             | 2020                |                     |
| United Kingdom      | 2020                |                     |
| China               | 2021                | 2025                |
| United States       | 2024                |                     |

*Matches QUESTIONS.md Q16: the 10% tipping year clusters on 2020 (Germany, France, United Kingdom, Denmark, EU27); Norway 2014, Netherlands 2016, Sweden 2019, China 2021, United States 2024. Norway crossed 50% first (2019), then Sweden (2022), Denmark (2024), Netherlands and China (2025).*

## 14. Q9 (continued) -- Cross-section 2022 by share band: how many of the

```sql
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
```

| share_band_2022 | n_countries |
|-----------------|-------------|
| under 10%       | 39          |
| 10-25%          | 9           |
| 25-50%          | 8           |
| 50% or more     | 3           |

*39 of the 59 regression-sample countries were still under 10% in 2022; 9 at 10-25%, 8 at 25-50%, only 3 at 50% or more (Norway 89.0%, Iceland 69.0%, Sweden 54.0%). The regression itself (slope +10.63, R-squared 0.189, p = 0.0006) is checked in Python (ev-verify.py).*

## 15. Q19 -- Europe 2025, top 10: EV share among the 31 tile-map countries

```sql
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
```

| rank | country        | iso | ev_share_pct_2025 |
|------|----------------|-----|-------------------|
| 1    | Norway         | NOR | 97                |
| 2    | Denmark        | DNK | 71                |
| 3    | Iceland        | ISL | 62                |
| 4    | Sweden         | SWE | 61                |
| 5    | Netherlands    | NLD | 58                |
| 6    | Finland        | FIN | 57                |
| 7    | Belgium        | BEL | 44                |
| 8    | Portugal       | PRT | 38                |
| 9    | Luxembourg     | LUX | 35                |
| 9    | United Kingdom | GBR | 35                |

*Matches QUESTIONS.md Q19: Norway 97.0%, Denmark 71.0%, Iceland 62.0%, Sweden 61.0%, Netherlands 58.0%, Finland 57.0%, Belgium 44.0%, Portugal 38.0%, United Kingdom 35.0% and Luxembourg 35.0%. Germany (30.0%) is #14 of the 31, behind Switzerland (34.0%), Ireland (34.0%) and Austria (31.0%). European median 22.0%, 15 of 31 at 25% or more (checked in Python, ev-verify.py).*
