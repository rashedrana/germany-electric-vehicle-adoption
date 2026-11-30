# Von 140 auf 860.000: Die Verbreitung von Elektroautos in Deutschland, 2010–2025

Ein Datenanalyse-Projekt (Python + SQL) darüber, wie Elektroautos von
einer Rundungsgröße zu 30 % der Neuzulassungen in Deutschland wurden,
und was passierte, als die Kaufprämie plötzlich gestrichen wurde.
Deutschland wird mit europäischen Vergleichsländern, China, den USA
und der Welt verglichen, um zu zeigen, dass der Einbruch 2023–2024
ein deutsches Politikereignis war und kein Marktzusammenbruch.

**Daten (100 % echt, veröffentlichte Quellen):** Verkaufs- und
Marktanteilsreihen für Elektroautos der Internationalen
Energieagentur (Global EV Outlook), über Our World in Data; BIP pro
Kopf von der Weltbank über den OWID-CO₂-Datensatz, siehe
`src/download_data.py`. Jede Zahl unten wird von `src/analysis.py` /
`sql/queries.sql` erzeugt und in `outputs/results.json` /
`outputs/sql_results.md` gespeichert; nichts ist von Hand eingetippt.
„Elektroauto" bedeutet hier durchgehend batterieelektrisch plus
Plug-in-Hybrid, wie in den IEA-Reihen.

## Wichtigste Ergebnisse

1. **Fünfzehn Jahre fast ununterbrochenes Wachstum.** Deutschland
   verkaufte **140** Elektroautos im Jahr 2010 und **860.000** im Jahr
   2025 (ein Anstieg um das 6.142,9-Fache); der Elektroanteil an den
   Neuzulassungen stieg von **0,005 % auf 30,0 %**. Die Verkäufe
   wuchsen zwischen 2010 und 2022 mit **106,3 % pro Jahr** (CAGR) und
   verdoppelten sich etwa alle **1,1 Jahre**.
2. **Der Durchbruch kam 2020.** Die Verkäufe sprangen in einem Jahr
   um **261,1 %** (108.000 → 390.000) und der Anteil kletterte von
   3 % auf 14 %, als die Kaufprämie auf bis zu 9.000 € erhöht wurde
   und das EU-Flottenziel von 95 g CO₂/km in Kraft trat.
3. **Der Förderschock 2023–2024.** Nachdem der Umweltbonus im Januar
   2023 gekürzt und im Dezember 2023 beendet wurde, fielen die
   deutschen Elektroverkäufe um **31,3 %** (830.000 → 570.000) und
   der Anteil um **11 Prozentpunkte** (31 % → 20 %), während der
   EU-27-Anteil stabil blieb und Frankreich (+4,0), die Niederlande
   (+13,0), das Vereinigte Königreich (+5,0) und China (+19,0 Punkte)
   alle zulegten. Deutschland war der drittgrößte Anteilsverlierer
   der Welt, nach Island (−26) und Neuseeland (−13); Neuseeland
   hatte ebenfalls gerade seine Kaufprämie, den Clean Car Discount,
   am 31. Dezember 2023 abgeschafft.
4. **Es war ein Anteilseinbruch, kein Markteinbruch.** Der
   abgeleitete Gesamtmarkt für Neuwagen lag 2022 bei 2,68 Millionen
   und 2024 bei 2,85 Millionen (+6,4 %): Die Käufer kauften weiter
   Autos, sie kauften nur keine Elektroautos mehr.
5. **Die Erholung 2025 kam ohne Prämie.** Die Verkäufe stiegen um
   **50,9 %** auf einen Rekord von **860.000** und der Anteil erholte
   sich auf **30,0 %**, noch bevor die neue einkommensabhängige
   Kaufprämie (ab 1. Januar 2026) existierte.
6. **Dritter beim Absatz, 19. beim Anteil.** 2025 war Deutschland
   der drittgrößte Elektromarkt der Welt (860.000 Verkäufe, 4,1 % der
   weltweit verkauften 21,2 Millionen), aber nur 19. von 59 Ländern
   nach Anteil, hinter Norwegen (97 %), Dänemark (71 %), den
   Niederlanden (58 %) und China (53 %).
7. **Einkommen erklärt wenig.** Über 59 Länder im Jahr 2022 steigt
   der Elektroanteil mit dem logarithmierten BIP pro Kopf
   (OLS-Steigung 10,63 Punkte je Log-Einheit, R² = 0,19, p = 0,0006),
   aber Deutschland lag **11,2 Punkte über** seinem
   einkommensprognostizierten Anteil (31,0 % gegenüber 19,8 %):
   Politik, nicht Einkommen, leistet die Hauptarbeit.
8. **Das Ziel für 2030 ist auf diesem Weg unerreichbar.** Die
   kumulierten Elektroverkäufe lagen bis 2025 bei **4,34 Millionen**;
   um bis 2030 15 Millionen Elektroautos auf der Straße zu haben,
   braucht es etwa **2,13 Millionen Verkäufe pro Jahr**, das
   **2,48-Fache** des Rekordtempos von 2025.

## Hinter dem Dashboard

Das interaktive Dashboard (`dashboard/`, auch live auf der
Portfolio-Website) beantwortet 19 Geschäftsfragen (siehe
`dashboard/powerbi/QUESTIONS.md`), jede mit einem anderen
Visualisierungstyp. Seine Filter (Länder-Schaltflächen, Fokusjahr-
Schieberegler, Kennzahlen-Umschalter) steuern die KPI-Karten, das
Trenddiagramm, den Ländervergleich, das Wachstumsdiagramm nach Jahren
und das Marktaufteilungsdiagramm; acht Panels sind feste Vergleiche
und tragen eine sichtbare Kennzeichnung „Fixed comparison — ignores
slicers by design". Weitere Dateien: `dashboard/powerbi/queries.sql` +
`sql_results.md` (die Fragen in SQL beantwortet), `DATA_DICTIONARY.md`
(das Sternschema dokumentiert), `PIPELINE.md` + `src/etl_pipeline.py`
(wie jede abgeleitete Datei erstellt und geprüft wird),
`notebooks/ev_key_numbers.ipynb` (die Kennzahlen in Python
nachgerechnet) und `outputs/EV_KPI_Workbook.xlsx`
(KPI-Arbeitsmappe).

## Projektstruktur

```
germany-electric-vehicle-adoption/
├── README.md                 # diese README auf Englisch
├── README_DE.md              # diese README auf Deutsch
├── PIPELINE.md               # ETL: Quelle → Extract → Transform → Load
├── requirements.txt
├── data/
│   ├── ev-sales.csv            # IEA via OWID: verkaufte Elektroautos
│   ├── ev-share.csv            # IEA via OWID: Elektroanteil an Neuwagen
│   ├── owid-co2-data.csv       # OWID: BIP pro Kopf (bis 2022)
│   └── analysis_subset.csv     # Deutschland + Vergleichsländer, 2010-2025
├── src/
│   ├── download_data.py        # die drei Quelldatensätze herunterladen
│   ├── analysis.py             # alle Kennzahlen -> outputs/results.json
│   ├── build_db.py             # ev.db erstellen, sql/queries.sql ausführen
│   ├── figures.py              # 8 Abbildungen, 300 dpi -> outputs/figures/
│   └── etl_pipeline.py         # Sternschema-CSVs neu erstellen + prüfen
├── notebooks/
│   └── ev_key_numbers.ipynb    # Kennzahlen in Python nachgerechnet
├── sql/queries.sql             # 9 dokumentierte SQL-Abfragen
├── dashboard/
│   ├── index.html              # interaktives Web-Dashboard
│   ├── template.html           # Quellvorlage des Dashboards
│   ├── data.json               # Dashboard-Daten (beim Build eingebettet)
│   ├── model.html              # Datenmodell-Seite
│   └── powerbi/
│       ├── data/               # Sternschema-CSVs (2.999 Faktzeilen)
│       ├── QUESTIONS.md        # 19 Geschäftsfragen, 19 Visualisierungstypen
│       ├── DAX_measures.md     # DAX-Kennzahlen zum Kopieren
│       ├── model_diagram.md    # Sternschema-Diagramm
│       ├── layout_spec.md      # Seitenlayout
│       ├── queries.sql         # 15 SQL-Abfragen über das Sternschema
│       ├── sql_results.md      # die Abfrageergebnisse
│       └── DATA_DICTIONARY.md  # jede Tabelle und Spalte dokumentiert
├── outputs/
│   ├── results.json            # alle Kennzahlen
│   ├── germany_yearly.csv      # Deutschland 2010-2025
│   ├── regression_2022.csv     # Eingabe der Länderregression
│   ├── sql_results.md          # Abfrageergebnisse
│   ├── EV_KPI_Workbook.xlsx    # KPI-Arbeitsmappe (5 Blätter)
│   └── figures/fig1_...fig8_...png
└── paper/
    ├── paper.md                # vollständiges Paper (einspaltige Quelle)
    ├── paper_twocol.md         # dasselbe Paper (zweispaltige Quelle)
    ├── paper.docx / paper_twocol.docx
    └── build_journal.py        # Journal-Format-Builder (Times New Roman)
```

Die Paper-PDFs sind **nicht** in diesem Repository, so ist es
beabsichtigt: Der Autor hält sie bis zur Einreichung bei einer
Zeitschrift von GitHub fern. Das Paper liegt hier als `.md` und
`.docx` vor.

## Reproduktion

```bash
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
python src/download_data.py
python src/analysis.py
python src/build_db.py
python src/figures.py
python paper/build_journal.py paper/paper_twocol.md --two-col
python paper/build_journal.py paper/paper.md
```

## Paper

Rashed Rana (2026). „From 140 to 860,000: Electric Vehicle Adoption
in Germany, 2010–2025 — Growth, the Subsidy Shock, and the European
Comparison." Manuskript, vorbereitet zur Einreichung bei einer
Zeitschrift. Das Paper wurde mit KI-Unterstützung bei Datenanalyse
und Textentwurf erstellt, unter der Leitung des Autors; alle
Ergebnisse wurden mit dem Code in diesem Repository aus den
veröffentlichten Datensätzen berechnet.
