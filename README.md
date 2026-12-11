# AgriSense AI: Indian crop yield & monsoon analysis

**Website:** https://amanmalik06.github.io/AgriSense-AI/ (see the [Findings](https://amanmalik06.github.io/AgriSense-AI/findings.html) page)

AgriSense AI began as an idea submission for the Microsoft Student Cup: a decision-support tool that
would turn farm data into advice on yield, irrigation and crop risk. The website describes that idea.
What it didn't have was any actual data behind it, so I went back and did the analysis an idea like
this should start from.

I used 17 years of district-level crop statistics from the Ministry of Agriculture and IMD monsoon
rainfall to answer a few questions: is India growing more food because farmers plant more land or
because each hectare yields more? Which states are furthest behind, and what is that worth? And how
much does a bad monsoon still hurt?

**Tools:** SQL (DuckDB), Python (pandas, matplotlib), Jupyter, HTML/CSS for the site.

---

## Key findings

| | Finding |
|---|---|
| **84%** | of the growth in rice output (2002-04 to 2016-18) came from higher yield. Output rose 47%, area just 6%. |
| **8.6 MT** | of extra rice a year if the 11 below-median states reached the median state's yield (2.42 t/ha) on land they already farm. That's about 7% of the total. |
| **2/3** | of that gap sits in three states: Chhattisgarh (2.9 MT), Odisha (1.6 MT) and Jharkhand (1.0 MT). |
| **r = 0.88** | between monsoon rainfall and kharif rice yield in Chhattisgarh. Each 1% of missing rain costs about 1.1% of yield. Punjab's slope is close to zero. |
| **6-8%** | of national kharif rice yield lost in the 2002, 2009 and 2015 droughts. 2014 (19% short) was the exception. |
| **82%** | of sugarcane comes from the top 10% of districts (potato 77%, arhar 76%, soybean 75%), versus about 41-43% for rice and wheat. |
| **7.4% a year** | rice yield growth in Madhya Pradesh (0.81 to 2.19 t/ha). The laggard states are catching up fastest; Punjab grew about 1% a year. |

### Cereals grew through yield, pulses and soybean through land
![Area vs yield change](images/02_area_vs_yield.png)

Wheat is more mixed (area +20%, yield +38%). Gram and arhar more than doubled, but about half of that
came from planting more land. Soybean is almost all area (+64% area, +18% yield). Bajra, jowar and
groundnut lost area but made some of it back through yield.

### The yield gap is in the east and centre
![Rice yield gap](images/03_rice_yield_gap.png)

Punjab gets 4.1 t/ha from its rice. Chhattisgarh, with more rice land than Punjab, gets 1.7. The
wheat gap is much smaller (about 2 MT) and is mostly Maharashtra.

### Rainfed states still move with the monsoon
![Monsoon sensitivity](images/04_monsoon_sensitivity.png)

I remove each state's straight-line yield trend first, so that steady improvement doesn't hide the
weather signal, then compare what's left with the June-September rainfall departure from the 1961-2010 average.

| State | Kharif rice area (Mha) | Correlation | Yield % per 1% rain | Worst year |
|---|---|---|---|---|
| Chhattisgarh | 3.90 | 0.88 | 1.11 | 2002 (-36%) |
| Karnataka | 1.05 | 0.69 | 0.21 | 2002 (-10%) |
| Uttar Pradesh | 5.73 | 0.64 | 0.19 | 2015 (-10%) |
| Odisha | 4.04 | 0.45 | 0.57 | 2002 (-37%) |
| Bihar | 3.21 | 0.36 | 0.47 | 2010 (-41%) |
| Punjab | 2.76 | 0.36 | 0.04 | 2002 (-6%) |
| West Bengal | 4.25 | -0.09 | -0.02 | 2007 (-4%) |

![Drought years](images/05_drought_years.png)

### A few districts decide some crops
![District concentration](images/06_district_concentration.png)

At state level, rice covers 88% of Odisha's reported cropped area and 74% of Chhattisgarh's.
Put that next to the monsoon numbers and Chhattisgarh stands out: one crop, low yields and high weather exposure.

### What I'd recommend
1. **The cheapest extra rice is in the east.** Closing the gap to the median is worth about 8.6 MT a year with no new land. Chhattisgarh, Odisha and Jharkhand are where to start.
2. **Put irrigation and crop insurance money where the correlation is high:** Chhattisgarh, Odisha, Bihar. Punjab and West Bengal rice barely react to the monsoon.
3. **Track concentration risk.** For sugarcane, potato, arhar and soybean, a few dozen districts decide the national crop, so district-level early warning matters more than state averages.
4. **Pulses growth has been land-led.** Yields need to carry more of it, because area can't keep expanding.

---

## Data

| Dataset | Rows | Years | Source |
|---|---|---|---|
| District-wise Area, Production & Yield (55 crops) | 345,336 | 1997-2020 | Directorate of Economics & Statistics, Ministry of Agriculture, via data.gov.in |
| IMD sub-division monthly rainfall (30 sub-divisions) | 3,030 | 1915-2015 | India Meteorological Department, via data.gov.in |

Both are open government data. Exact files and the mirrors I downloaded them from are listed in
[`data/raw/SOURCES.md`](data/raw/SOURCES.md).

## Data cleaning

The raw file looks tidy but isn't. Everything below happens in [`sql/01_load_and_clean.sql`](sql/01_load_and_clean.sql),
and [`sql/02_quality_checks.sql`](sql/02_quality_checks.sql) reports the counts.

| Issue | Rows | What I did |
|---|---|---|
| Missing production | 4,948 | dropped |
| Duplicate district/crop/season/year keys | 600 | summed (usually one big row plus a tiny one) |
| Reported yield doesn't equal production / area | 3,744 | ignored the column and recomputed yield |
| Area more than 5x off from the same district's nearby years | 5,957 (1.7%) | flagged and dropped |
| Coconut in nuts, cotton/jute in bales | n/a | kept for area, excluded from tonnage |
| Telangana only exists from 2013 | n/a | merged with Andhra Pradesh for a consistent series |
| 1997 covers 23 states; 2019 looks like a reporting change; 2020 has one state | n/a | trend window set to 2002-2018 |

The outlier rule catches real errors. For example, Odisha's 2012 summer rice shows 623,000 ha in
Balangir against a usual 3,500, which on its own would have tripled the state's rice area that year.

## How it's built

```
data/raw/          original files (APY gzipped) + SOURCES.md
sql/
  01_load_and_clean.sql    load, trim, fix states, dedupe, flag outliers, rainfall to monsoon totals
  02_quality_checks.sql    quality report, top outliers, coverage by year
  03_analysis.sql          one view per question (q1 ... q8)
src/
  run_pipeline.py          runs the SQL in DuckDB and exports every q_ view to data/processed/
  plot_style.py            shared chart style
notebooks/
  agrisense_analysis.ipynb  walkthrough: runs the pipeline, shows the tables, draws the charts
data/processed/    query outputs as CSV, plus state_crop_year.csv for dashboards
images/            charts used here and on the website
*.html, style.css  the AgriSense AI website (GitHub Pages)
```

The heavy lifting is in SQL: window functions for the outlier check and district ranking,
`regr_slope` / `regr_intercept` for detrending, `corr` for the rainfall link, and `filter` clauses
for the period comparisons. Python only runs the SQL and draws charts.

`data/processed/state_crop_year.csv` (state x crop x year, area/production/yield) and
`rain_state_monsoon.csv` are clean, tidy tables meant to be loaded straight into Power BI or Tableau.

## Run it

```bash
pip install -r requirements.txt
python src/run_pipeline.py                 # builds data/agrisense.duckdb and data/processed/*.csv
jupyter notebook notebooks/agrisense_analysis.ipynb
```

## Limitations

- District roll-ups don't match the ministry's official national estimates exactly, so I lean on comparisons between states, shares and ratios rather than absolute national tonnage.
- IMD sub-divisions don't line up neatly with states. Where a state has several, I take a plain average, and the rainfall file ends in 2015.
- Rainfall correlation isn't causation. Prices, seed varieties, pests and irrigation expansion all move yields too.
- The "yield gap" uses the median state as the target. That's a reachable benchmark, not an agronomic potential.

## What's next

- Add irrigation coverage by state to test whether it explains the weak rainfall link in Punjab and West Bengal
- Extend rainfall past 2015 and add the 2019-2023 APY releases once they're reconciled
- Build a Power BI dashboard on `state_crop_year.csv`, as the original AgriSense idea planned
- Try a simple yield model (trend + rainfall) per state as the first piece of the "AI" in AgriSense AI

---

Aman Malik · [GitHub](https://github.com/AmanMalik06)
