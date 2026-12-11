-- 02_quality_checks.sql
-- One row per check. The pipeline writes this to data/processed/quality_report.csv.

create or replace view q_quality_report as
select 'raw rows'                                    as check_name, count(*)::double as value from apy_stg
union all select 'rows with missing production',      count(*) from apy_stg where production is null
union all select 'rows with zero production',         count(*) from apy_stg where production = 0
union all select 'duplicate keys (district/crop/year/season)', count(*) from apy_dedup where source_rows > 1
union all select 'reported yield != production/area (>0.01)',
          count(*) from apy_stg where area_ha > 0 and production is not null
                                      and abs(production / area_ha - yield_reported) > 0.01
union all select 'rows flagged as area outliers',     count(*) from apy_flagged where area_outlier
union all select 'rows in partial 2020 year',         count(*) from apy_stg where crop_year = 2020
union all select 'rows in crop_clean',                count(*) from crop_clean
union all select 'districts in crop_clean',           count(distinct state || district) from crop_clean
union all select 'crops in crop_clean',               count(distinct crop) from crop_clean
union all select 'rainfall subdivision-years',        count(*) from rain_monsoon
union all select 'rainfall nulls',                    count(*) from rain_raw where JUN is null or JUL is null or AUG is null or SEP is null;

-- The ten biggest outliers, so they can be eyeballed.
create or replace view q_top_outliers as
select state, district, crop, season, crop_year,
       round(area_ha) as area_ha, round(med_area) as typical_area_ha,
       round(area_ha / med_area, 1) as ratio
from apy_flagged
where area_outlier
order by abs(area_ha - med_area) desc
limit 10;

-- How many states report each year. 1997 is thin and 2020 has one state,
-- which is why the trend work uses 2002-2019.
create or replace view q_coverage_by_year as
select crop_year, count(distinct state) as states, count(distinct state || district) as districts,
       count(*) as rows
from crop_clean group by 1 order by 1;
