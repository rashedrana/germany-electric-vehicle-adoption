"""ETL pipeline — Germany EV adoption (EV project).

Formalises the extract → transform → load flow that was previously spread
across ``src/download_data.py``, ``src/analysis.py`` and the one-off build
of the Power BI star-schema CSVs (which had no saved builder — this script
is that builder, written from the committed files' verified structure).

Pipeline
--------
extract   read the two OWID electric-car downloads and the 2022
          cross-country regression extract (local copies in ``data/`` and
          ``outputs/``; download with ``src/download_data.py`` if the
          OWID files are missing — the live OWID download stays there,
          this script needs no network; ``outputs/regression_2022.csv``
          is produced by ``src/analysis.py``).
transform build the paper extract (``data/analysis_subset.csv``) and the
          Power BI star schema (``dashboard/powerbi/data/``):
          DimCountry / DimCountry_Full / DimYear / DimIndicator /
          FactCountryYear / FactIndicator / FactCountryYear_Full /
          FactIndicator_Full.
load      write the CSVs; optionally rebuild the SQLite database
          (``ev.db``) via ``src/build_db.py``.

Transform rules (verified against the committed files, 2026-11-30):
DimCountry_Full keys are the 64 entities of the sales file sorted by
country name (Australia 1 ... World 64; Germany 21; Rest of World has
no ISO code and an empty ISO_Code, key 45). EntityType is "Aggregate"
when the code starts with OWID_ or the entity is "Rest of World",
otherwise "Country". DimCountry is the 10 panel entities with the same
keys. FactCountryYear_Full is every sales row (823) left-joined with
the share file; FactCountryYear is its 10-country panel subset (159
rows: 10 countries x 16 years = 160 cells minus Denmark 2010, which
has no sales row. The paper extract analysis_subset.csv has 175 rows
because it also keeps the World aggregate, 11 entities x 16 years
minus Denmark 2010). The share stored in
the facts is the source share ROUNDED TO 4 dp with Python's round()
(the 22 sub-0.001% shares in the full table differ from the raw OWID
values, e.g. Brazil 2010: 0.00035 -> 0.0003); the panel countries are
unaffected, their raw shares are already 4 dp clean. Implied total
market is round(sales / (rounded share / 100)) and is computed from
the ROUNDED share (0 mismatches vs 22 using the raw share).
Cumulative sales are the running sum per entity over its available
years. Year-on-year growth is round((sales / previous-calendar-year
sales - 1) * 100, 1) and is null when the previous CALENDAR year is
missing (gap entities IDN/RUS/VNM: 68 nulls in the full table).
FactIndicator is the panel long table (indicator 1 = sales, 2 =
share, 159 rows each); FactIndicator_Full is 823 + 817 + 59 rows
(indicator 3 = GDP per capita 2022 from outputs/regression_2022.csv).
Both long tables are sorted by (IndicatorKey, CountryKey, YearKey),
the wide tables by (CountryKey, YearKey). One quirk: FactIndicator_Full
indicator 2 stores the RAW OWID share (all 817 rows match the source
file), while the wide tables and the panel long table store the share
rounded to 4 dp — the two agree for panel countries, whose raw shares
are already 4 dp clean.

Rounding: EVShare_Pct to 4 dp (Python round(), banker's rounding on
exact .5 cases — e.g. 0.00035 rounds to 0.0003 because the float is
0.00034999...); YoYGrowth_Pct to 1 dp; ImpliedTotalMarket to whole
cars. FactCountryYear stores ImpliedTotalMarket as an integer (no
missing shares in the panel); FactCountryYear_Full stores it as a
float because 6 sales rows have no share (Bulgaria 2020, Lithuania
2018, Rest of World 2013/2015/2019/2022), so the CSV shows
"803279.0" there and "14400000" in the panel file. CumulativeEVSales
is a float in both wide tables ("1440.0").

Usage:
    python src/etl_pipeline.py [--validate-only] [--out-dir DIR]
``--validate-only`` rebuilds everything in memory and compares it with
the committed CSVs without writing anything. ``--out-dir DIR`` writes
the rebuilt files under DIR (``DIR/data/`` and
``DIR/dashboard/powerbi/data/``) instead of the repo, for a rebuild test.
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd

REPO = Path(__file__).resolve().parent.parent
DATA = REPO / "data"
PB = REPO / "dashboard" / "powerbi" / "data"
OUTPUTS = REPO / "outputs"

# Panel entities (QUESTIONS.md / src/analysis.py PEERS + AGGREGATES).
# The star-schema panel is 10 entities; the paper extract keeps the
# World aggregate too (11 entities).
PANEL_CODES = ["DEU", "FRA", "GBR", "NLD", "DNK", "NOR", "CHN", "USA",
               "SWE", "OWID_EU27"]
EXTRACT_CODES = PANEL_CODES + ["OWID_WRL"]
YEARS = list(range(2010, 2026))

PHASES = ([(2010, 2019, "Take-off")] + [(2020, 2022, "Boom")]
          + [(2023, 2024, "Subsidy shock")] + [(2025, 2025, "Rebound")])

INDICATORS = [
    (1, "Electric cars sold (BEV + PHEV)", "EV_SALES", "Adoption",
     "cars"),
    (2, "Share of new cars that are electric", "EV_SHARE", "Adoption",
     "% of new cars"),
    (3, "GDP per capita (2011 int-$), 2022 cross-section", "GDPPC_2022",
     "Context", "2011 int-$"),
]

# Expected row counts (model_diagram.md, corrected: FactIndicator_Full
# is 823 + 817 + 59 = 1,699, not the "822 + 816" the diagram says).
EXPECTED_ROWS = {
    "analysis_subset": 175, "DimCountry": 10, "DimCountry_Full": 64,
    "DimYear": 16, "DimIndicator": 3, "FactCountryYear": 159,
    "FactIndicator": 318, "FactCountryYear_Full": 823,
    "FactIndicator_Full": 1699,
}


# ---------------------------------------------------------------- extract
def extract():
    """Read the OWID downloads + regression extract; return frames."""
    needed = [DATA / "ev-sales.csv", DATA / "ev-share.csv",
              OUTPUTS / "regression_2022.csv"]
    missing = [p for p in needed if not p.exists()]
    if missing:
        raise FileNotFoundError(
            "Missing source file(s): " + ", ".join(str(p) for p in missing)
            + " — run `python src/download_data.py` for the OWID files "
            "and `python src/analysis.py` for regression_2022.csv.")
    sales = pd.read_csv(DATA / "ev-sales.csv").rename(
        columns={"Electric cars sold": "ev_sales"})
    share = pd.read_csv(DATA / "ev-share.csv").rename(
        columns={"Share of new cars that are electric": "ev_share"})
    # Read gdppc with Python float(), NOT pandas' default C parser:
    # the C parser is off by 1 float64 ULP on 12 of the 59 gdppc
    # values (e.g. "15156.042521989499" parses to the double whose
    # repr is "15156.0425219895"), while float() is correctly rounded
    # and reproduces the committed FactIndicator_Full text exactly.
    reg = pd.read_csv(OUTPUTS / "regression_2022.csv",
                      converters={"gdppc": float})
    return {"sales": sales, "share": share, "regression": reg}


# -------------------------------------------------------------- transform
def build_paper_extract(frames):
    """Wide panel extract (data/analysis_subset.csv).

    Same merge as src/analysis.py: outer-join the two OWID files on
    Entity / Code / Year, keep the 10 panel entities and 2010-2025,
    sort by Code then Year.
    """
    df = frames["sales"].merge(frames["share"],
                               on=["Entity", "Code", "Year"], how="outer")
    df = df.sort_values(["Code", "Year"])
    sub = df[df.Code.isin(EXTRACT_CODES) & df.Year.isin(YEARS)]
    return sub[["Entity", "Code", "Year", "ev_sales", "ev_share"]] \
        .reset_index(drop=True)


def build_dimensions(frames):
    """DimCountry, DimCountry_Full, DimYear, DimIndicator."""
    sales = frames["sales"]
    share = frames["share"]
    # The share file's entities are a subset of the sales file's (the
    # only sales-only entity is Rest of World, which has no share rows).
    assert set(share.Entity.dropna()) <= set(sales.Entity.dropna()), \
        "share file has entities the sales file lacks"
    entities = (sales[["Entity", "Code"]].drop_duplicates()
                .sort_values("Entity").reset_index(drop=True))
    full_key = {}
    rows = []
    for i, r in entities.iterrows():
        key = int(i) + 1
        full_key[r.Entity] = key
        code = "" if pd.isna(r.Code) else r.Code
        etype = ("Aggregate" if str(code).startswith("OWID_")
                 or r.Entity == "Rest of World" else "Country")
        rows.append({"CountryKey": key, "Country": r.Entity,
                     "ISO_Code": code, "EntityType": etype})
    dim_country_full = pd.DataFrame(rows)
    panel = dim_country_full[
        dim_country_full.ISO_Code.isin(PANEL_CODES)].reset_index(drop=True)
    dim_country = panel

    def phase(year):
        for lo, hi, name in PHASES:
            if lo <= year <= hi:
                return name
        raise ValueError(year)

    dim_year = pd.DataFrame({
        "YearKey": YEARS, "Year": YEARS,
        "Phase": [phase(y) for y in YEARS]})
    dim_indicator = pd.DataFrame([
        {"IndicatorKey": key, "Indicator": name, "IndicatorCode": code,
         "Category": cat, "Unit": unit}
        for key, name, code, cat, unit in INDICATORS])
    return dim_country, dim_country_full, dim_year, dim_indicator, \
        full_key


def _wide_facts(frames, full_key):
    """FactCountryYear_Full: the 823 sales rows with derived columns."""
    sales = frames["sales"]
    share = frames["share"]
    df = sales.merge(share[["Entity", "Code", "Year", "ev_share"]],
                     on=["Entity", "Code", "Year"], how="left")
    df["CountryKey"] = df.Entity.map(full_key)
    # The share stored in the facts is rounded to 4 dp first; the
    # implied market is computed FROM that rounded share (verified:
    # 0 mismatches vs 22 using the raw share).
    df["EVShare_Pct"] = df.ev_share.map(
        lambda v: round(v, 4) if pd.notna(v) else v)
    df = df.sort_values(["CountryKey", "Year"]).reset_index(drop=True)
    cum, total, yoy = [], [], []
    by_entity = {}
    for r in df.itertuples():
        by_entity.setdefault(r.Entity, {})[r.Year] = r
    for r in df.itertuples():
        years = by_entity[r.Entity]
        cum.append(float(sum(x.ev_sales for x in years.values()
                             if x.Year <= r.Year)))
        if pd.notna(r.EVShare_Pct):
            total.append(float(round(r.ev_sales / (r.EVShare_Pct / 100))))
        else:
            total.append(np.nan)
        prev = years.get(r.Year - 1)
        if prev is None:
            yoy.append(np.nan)
        else:
            yoy.append(round((r.ev_sales / prev.ev_sales - 1) * 100, 1))
    out = pd.DataFrame({
        "CountryKey": df.CountryKey.astype(int),
        "YearKey": df.Year.astype(int),
        "EVSales": df.ev_sales.astype(int),
        "EVShare_Pct": df.EVShare_Pct,
        "CumulativeEVSales": cum,
        "ImpliedTotalMarket": total,
        "YoYGrowth_Pct": yoy,
    })
    return out.sort_values(["CountryKey", "YearKey"]) \
        .reset_index(drop=True)


def build_facts(frames, full_key, dim_country_full):
    """FactCountryYear, FactIndicator, FactCountryYear_Full,
    FactIndicator_Full."""
    fcyf = _wide_facts(frames, full_key)
    panel_keys = set(dim_country_full[
        dim_country_full.ISO_Code.isin(PANEL_CODES)].CountryKey)
    fcy = fcyf[fcyf.CountryKey.isin(panel_keys)].copy()
    # The panel has no missing shares, so its implied market is an
    # integer in the committed file ("14400000", not "14400000.0").
    assert fcy.ImpliedTotalMarket.notna().all()
    fcy["ImpliedTotalMarket"] = fcy.ImpliedTotalMarket.astype(int)
    fcy = fcy.sort_values(["CountryKey", "YearKey"]).reset_index(drop=True)

    def long(wide, indicators):
        parts = []
        for key, col in indicators:
            d = wide[["CountryKey", "YearKey"]].copy()
            d["IndicatorKey"] = key
            d["Value"] = wide[col].astype(float)
            parts.append(d)
        return (pd.concat(parts, ignore_index=True)
                .sort_values(["IndicatorKey", "CountryKey", "YearKey"])
                .reset_index(drop=True))

    fi = long(fcy, [(1, "EVSales"), (2, "EVShare_Pct")])
    # QUIRK (verified 2026-11-30): FactIndicator_Full indicator 2
    # stores the RAW OWID share, not the rounded share the wide tables
    # carry — all 817 rows match the raw source, only 795 match the
    # rounded value. The original build evidently built the full long
    # table from the source files while the wide tables round to 4 dp.
    # The panel long table (FI) is built from the panel wide table, so
    # its indicator 2 is the rounded share — the two agree for panel
    # countries, whose raw shares are already 4 dp clean.
    ind1 = long(fcyf, [(1, "EVSales")])
    share = frames["share"]
    ind2_raw = pd.DataFrame({
        "CountryKey": share.Entity.map(full_key).astype(int),
        "YearKey": share.Year.astype(int),
        "IndicatorKey": 2,
        "Value": share.ev_share.astype(float),
    })
    fif_parts = pd.concat([ind1, ind2_raw], ignore_index=True)
    reg = frames["regression"]
    iso2key = dict(zip(dim_country_full.ISO_Code,
                       dim_country_full.CountryKey))
    ind3 = pd.DataFrame({
        "CountryKey": reg.iso_code.map(iso2key).astype(int),
        "YearKey": 2022,
        "IndicatorKey": 3,
        "Value": reg.gdppc.astype(float),
    })
    fif = (pd.concat([fif_parts, ind3], ignore_index=True)
           .sort_values(["IndicatorKey", "CountryKey", "YearKey"])
           .reset_index(drop=True))
    return fcy, fi, fcyf, fif


def transform(frames):
    """Run the full transform; return a dict of table name -> DataFrame."""
    subset = build_paper_extract(frames)
    dc, dcf, dy, di, full_key = build_dimensions(frames)
    fcy, fi, fcyf, fif = build_facts(frames, full_key, dcf)
    return {
        "analysis_subset": subset,
        "DimCountry": dc, "DimCountry_Full": dcf, "DimYear": dy,
        "DimIndicator": di, "FactCountryYear": fcy, "FactIndicator": fi,
        "FactCountryYear_Full": fcyf, "FactIndicator_Full": fif,
    }


# ------------------------------------------------------------------ load
def load(tables, out_pb=PB, out_data=DATA):
    """Write the rebuilt tables to their committed locations."""
    out_data.mkdir(parents=True, exist_ok=True)
    out_pb.mkdir(parents=True, exist_ok=True)
    tables["analysis_subset"].to_csv(
        out_data / "analysis_subset.csv", index=False)
    for name in ("DimCountry", "DimCountry_Full", "DimYear",
                 "DimIndicator", "FactCountryYear", "FactIndicator",
                 "FactCountryYear_Full", "FactIndicator_Full"):
        tables[name].to_csv(out_pb / f"{name}.csv", index=False)
    return len(tables)


# ------------------------------------------------------------- validate
def validate(tables):
    """Compare rebuilt tables against the committed CSVs; print a report.

    Returns the number of failing checks (0 = exact reproduction).
    """
    committed = {
        "analysis_subset": DATA / "analysis_subset.csv",
        "DimCountry": PB / "DimCountry.csv",
        "DimCountry_Full": PB / "DimCountry_Full.csv",
        "DimYear": PB / "DimYear.csv",
        "DimIndicator": PB / "DimIndicator.csv",
        "FactCountryYear": PB / "FactCountryYear.csv",
        "FactIndicator": PB / "FactIndicator.csv",
        "FactCountryYear_Full": PB / "FactCountryYear_Full.csv",
        "FactIndicator_Full": PB / "FactIndicator_Full.csv",
    }
    sort_keys = {
        "analysis_subset": ["Code", "Year"],
        "DimCountry": ["CountryKey"], "DimCountry_Full": ["CountryKey"],
        "DimYear": ["YearKey"], "DimIndicator": ["IndicatorKey"],
        "FactCountryYear": ["CountryKey", "YearKey"],
        "FactIndicator": ["IndicatorKey", "CountryKey", "YearKey"],
        "FactCountryYear_Full": ["CountryKey", "YearKey"],
        "FactIndicator_Full": ["IndicatorKey", "CountryKey", "YearKey"],
    }
    # Tolerances: the rebuild is expected to be exact (maxdiff 0.0).
    # 0.01 absorbs at most 1 float64 ULP on the largest values
    # (implied markets up to ~2.5e7) if a future pandas version rounds
    # differently; a wrong formula or rounding rule differs by far more.
    # analysis_subset and the dimensions must match exactly.
    tol = {"FactCountryYear": 0.01, "FactCountryYear_Full": 0.01,
           "FactIndicator": 0.01, "FactIndicator_Full": 0.01}.get
    bad = 0
    for name, path in committed.items():
        new = tables[name].sort_values(
            sort_keys[name]).reset_index(drop=True)
        old = pd.read_csv(path).sort_values(
            sort_keys[name]).reset_index(drop=True)
        if list(new.columns) != list(old.columns):
            print(f"FAIL {name}: columns differ "
                  f"{list(new.columns)} vs {list(old.columns)}")
            bad += 1
            continue
        if len(new) != len(old):
            print(f"FAIL {name}: row count {len(new)} vs committed "
                  f"{len(old)} (expected {EXPECTED_ROWS[name]})")
            bad += 1
            continue
        if len(new) != EXPECTED_ROWS[name]:
            print(f"FAIL {name}: row count {len(new)} != expected "
                  f"{EXPECTED_ROWS[name]}")
            bad += 1
        maxdiff = 0.0
        ndiff = 0
        for col in new.columns:
            if pd.api.types.is_numeric_dtype(new[col]):
                a = new[col].to_numpy(dtype=float)
                b = old[col].to_numpy(dtype=float)
                diff = np.abs(a - b)
                both_nan = np.isnan(a) & np.isnan(b)
                maxdiff = max(maxdiff, float(np.nanmax(
                    np.where(both_nan, 0.0, diff))))
                ndiff += int(((diff > 1e-9) & ~both_nan).sum())
                ndiff += int((np.isnan(a) != np.isnan(b)).sum())
            elif not new[col].fillna("").astype(str).equals(
                    old[col].fillna("").astype(str)):
                # fillna("") because pandas reads an empty CSV cell
                # (Rest of World's empty ISO_Code) as NaN.
                print(f"FAIL {name}: non-numeric column {col} differs")
                bad += 1
        t = tol(name, 0.0)
        status = "OK  " if maxdiff <= t + 1e-9 else "DIFF"
        if maxdiff > t + 1e-9:
            bad += 1
        print(f"{status} {name}: {len(new)} rows, max abs numeric "
              f"difference vs committed = {maxdiff:g} "
              f"(cells differing at all: {ndiff})")
    # Spot values (Germany; the numbers the paper and dashboard cite).
    fcy = tables["FactCountryYear"]
    deu = fcy[fcy.CountryKey == 21].set_index("YearKey")
    spots = [
        ("DEU EV sales 2010", deu.loc[2010, "EVSales"], 140),
        ("DEU EV sales 2025", deu.loc[2025, "EVSales"], 860000),
        ("DEU EV share 2010", deu.loc[2010, "EVShare_Pct"], 0.0049),
        ("DEU EV share 2025", deu.loc[2025, "EVShare_Pct"], 30.0),
        ("DEU cumulative sales 2025",
         deu.loc[2025, "CumulativeEVSales"], 4341480.0),
        ("DEU implied total market 2022",
         deu.loc[2022, "ImpliedTotalMarket"], 2677419),
        ("DEU YoY growth 2020", deu.loc[2020, "YoYGrowth_Pct"], 261.1),
        ("DEU YoY growth 2025", deu.loc[2025, "YoYGrowth_Pct"], 50.9),
    ]
    fcyf = tables["FactCountryYear_Full"]
    spots.append(("fact rows total (panel + full)",
                  float(len(fcy) + len(fcyf) + len(tables["FactIndicator"])
                        + len(tables["FactIndicator_Full"])), 2999.0))
    spots.append(("cross-section countries (n)",
                  float(len(tables["FactIndicator_Full"]
                            [tables["FactIndicator_Full"]
                             .IndicatorKey == 3])), 59.0))
    fi = tables["FactIndicator"]
    spots.append(("DEU cumulative sales 2025 (via FI, key 1)",
                  float(fi[(fi.CountryKey == 21) & (fi.YearKey == 2025)
                           & (fi.IndicatorKey == 1)]["Value"].iloc[0]),
                  860000.0))
    for label, got, want in spots:
        ok = abs(got - want) <= 0.01
        print(f"{'OK  ' if ok else 'FAIL'} spot {label}: {got} "
              f"(expected {want})")
        bad += 0 if ok else 1
    return bad


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--validate-only", action="store_true",
                    help="rebuild in memory and compare; write nothing")
    ap.add_argument("--out-dir", default=None,
                    help="write rebuilt files under DIR/data and "
                    "DIR/dashboard/powerbi/data instead of the repo")
    args = ap.parse_args(argv)
    frames = extract()
    print(f"extract: ev-sales.csv ({len(frames['sales'])} rows), "
          f"ev-share.csv ({len(frames['share'])} rows), "
          f"regression_2022.csv ({len(frames['regression'])} rows)")
    tables = transform(frames)
    for name, df in tables.items():
        print(f"transform: {name}: {len(df)} rows")
    bad = validate(tables)
    if args.validate_only:
        print("validate-only: nothing written; "
              f"{'EXACT REPRODUCTION' if bad == 0 else f'{bad} check(s) failed'}")
        return 0 if bad == 0 else 1
    if bad:
        print(f"validation failed ({bad} check(s)); refusing to write")
        return 1
    if args.out_dir:
        root = Path(args.out_dir)
        load(tables, out_pb=root / "dashboard" / "powerbi" / "data",
             out_data=root / "data")
        print(f"load: CSVs written under {root}/")
    else:
        load(tables)
        print("load: CSVs written to data/ and dashboard/powerbi/data/")
    print("next: python src/build_db.py  (rebuilds ev.db + sql results)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
