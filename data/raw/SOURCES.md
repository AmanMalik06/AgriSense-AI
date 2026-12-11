# Raw data sources

| File | What it is | Original publisher | Where I downloaded it |
|---|---|---|---|
| `apy_district_crop_1997_2020.csv.gz` | District-wise Area, Production and Yield for 55 crops, 1997 to 2020 (345,336 rows). Gzipped, otherwise unchanged. | Directorate of Economics & Statistics, Ministry of Agriculture & Farmers Welfare, published on data.gov.in | Copy in [suresh-pradeep/Crop-Production-Analysis-India](https://github.com/suresh-pradeep/Crop-Production-Analysis-India) (`APY.csv`) |
| `imd_subdivision_rainfall_1915_2015.csv` | Monthly rainfall (mm) for 30 IMD meteorological sub-divisions, 1915 to 2015 | India Meteorological Department, published on data.gov.in | Copy in [Dyalog/APLCourse](https://github.com/Dyalog/APLCourse) (`docs/assets/IndiaRainfall.csv`) |

Both datasets are released on data.gov.in under the Government Open Data License - India.
I used these mirrored copies because they were easy to fetch reproducibly. They have the same column
layout and naming as the data.gov.in releases, but if you're relying on the numbers for anything
serious, pull the latest files straight from the portal.

Known quirks of the raw files (all handled in `sql/01_load_and_clean.sql`):
- trailing spaces in headers and values (`"District "`, `"Kharif     "`)
- Telangana appears only from 2013; earlier its districts sit under Andhra Pradesh
- coconut is in nuts, cotton in bales of 170 kg, jute/mesta/sannhamp in bales of 180 kg
- "MATATHWADA" is the source's own spelling of Marathwada
