-- 01_load_and_clean.sql
-- Loads the raw district-level APY file and the IMD rainfall file, then builds
-- a clean fact table. Everything downstream reads from `crop_clean`.

-- 1. Raw load. The file has stray spaces in headers and values and a handful
--    of quoted fields, so read everything as text first and cast later.
create or replace table apy_raw as
select *
from read_csv('data/raw/apy_district_crop_1997_2020.csv.gz',
              header = true, all_varchar = true, quote = '"', strict_mode = false);

-- 2. Typed + trimmed staging table.
create or replace table apy_stg as
select
    trim(State)                         as state_raw,
    upper(trim(District))               as district,
    trim(regexp_replace(Crop, '\s+', ' ', 'g')) as crop,
    cast(Crop_Year as integer)          as crop_year,
    trim(Season)                        as season,
    try_cast(Area as double)            as area_ha,
    try_cast(Production as double)      as production,
    try_cast(Yield as double)           as yield_reported
from apy_raw;

-- 3. State name fixes. Telangana only appears from 2013 (before that its
--    districts sit under Andhra Pradesh), so the two are merged to keep the
--    time series comparable. Same idea for the two Dadra spellings.
create or replace table state_map as
select * from (values
    ('Andhra Pradesh',            'Andhra Pradesh + Telangana'),
    ('Telangana',                 'Andhra Pradesh + Telangana'),
    ('CHANDIGARH',                'Chandigarh'),
    ('THE DADRA AND NAGAR HAVELI','Dadra and Nagar Haveli'),
    ('Laddak',                    'Ladakh'),
    ('Andaman and Nicobar Island','Andaman and Nicobar Islands')
) t(state_raw, state);

-- 4. Crops that are not reported in tonnes (coconut is in nuts, cotton/jute/
--    mesta/sannhamp in bales) or that are aggregates of other rows.
create or replace table crop_ref as
select * from (values
    ('Coconut','nuts', false), ('Cotton(lint)','bales of 170 kg', false),
    ('Jute','bales of 180 kg', false), ('Mesta','bales of 180 kg', false),
    ('Sannhamp','bales of 180 kg', false),
    ('Oilseeds total','aggregate row', false), ('other oilseeds','aggregate row', false)
) t(crop, unit_note, tonnes_ok);

create or replace table crop_group as
select * from (values
    ('Rice','Cereals'),('Wheat','Cereals'),('Maize','Cereals'),('Jowar','Cereals'),
    ('Bajra','Cereals'),('Ragi','Cereals'),('Barley','Cereals'),('Small millets','Cereals'),
    ('Other Cereals','Cereals'),
    ('Gram','Pulses'),('Arhar/Tur','Pulses'),('Moong(Green Gram)','Pulses'),('Urad','Pulses'),
    ('Masoor','Pulses'),('Horse-gram','Pulses'),('Moth','Pulses'),('Khesari','Pulses'),
    ('Cowpea(Lobia)','Pulses'),('Peas & beans (Pulses)','Pulses'),('Other Kharif pulses','Pulses'),
    ('Other Rabi pulses','Pulses'),('Other Summer Pulses','Pulses'),
    ('Groundnut','Oilseeds'),('Rapeseed &Mustard','Oilseeds'),('Soyabean','Oilseeds'),
    ('Sunflower','Oilseeds'),('Sesamum','Oilseeds'),('Castor seed','Oilseeds'),
    ('Linseed','Oilseeds'),('Niger seed','Oilseeds'),('Safflower','Oilseeds'),
    ('Sugarcane','Cash crops'),('Cotton(lint)','Cash crops'),('Jute','Cash crops'),
    ('Mesta','Cash crops'),('Tobacco','Cash crops'),('Guar seed','Cash crops'),
    ('Potato','Horticulture'),('Onion','Horticulture'),('Banana','Horticulture'),
    ('Tapioca','Horticulture'),('Sweet potato','Horticulture'),('Coconut','Horticulture'),
    ('Arecanut','Horticulture'),('Cashewnut','Horticulture'),
    ('Dry chillies','Spices'),('Turmeric','Spices'),('Ginger','Spices'),('Garlic','Spices'),
    ('Coriander','Spices'),('Black pepper','Spices'),('Cardamom','Spices')
) t(crop, crop_group);

-- 5. Exact duplicate keys: the same district/crop/year/season reported twice.
--    Most are a large row plus a tiny one (looks like a sub-district entry), so
--    they are summed rather than dropped.
create or replace table apy_dedup as
select
    coalesce(m.state, s.state_raw) as state,
    s.district, s.crop, s.crop_year, s.season,
    sum(s.area_ha)     as area_ha,
    sum(s.production)  as production,
    count(*)           as source_rows
from apy_stg s
left join state_map m using (state_raw)
where s.crop is not null
group by all;

-- 6. Outlier flag. A row is suspicious when its area is more than 5x (or less
--    than a fifth of) the median area for the same district/crop/season in the
--    surrounding years (+-3 years, excluding the year itself). Comparing with
--    nearby years rather than the whole history keeps genuine long-run shifts
--    (e.g. a crop slowly spreading through a district) from being flagged.
--    Example it catches: Odisha summer rice in 2012 is ~29x the usual area.
create or replace table apy_flagged as
with nb as (
    select a.state, a.district, a.crop, a.season, a.crop_year,
           median(b.area_ha) as med_area, count(b.area_ha) as n_neighbours
    from apy_dedup a
    join apy_dedup b
      on  b.state = a.state and b.district = a.district and b.crop = a.crop
      and b.season = a.season and b.crop_year between a.crop_year - 3 and a.crop_year + 3
      and b.crop_year <> a.crop_year and b.area_ha > 0
    group by all
)
select d.*,
       nb.med_area,
       coalesce(nb.n_neighbours >= 3 and nb.med_area >= 100
                and (d.area_ha > 5 * nb.med_area or d.area_ha < nb.med_area / 5), false) as area_outlier
from apy_dedup d
left join nb using (state, district, crop, season, crop_year);

-- 7. Final clean table: drops the partial 2020 year, rows with no production,
--    zero area and flagged outliers.
create or replace table crop_clean as
select
    f.state, f.district, f.crop, coalesce(g.crop_group, 'Other') as crop_group,
    f.crop_year, f.season, f.area_ha, f.production,
    f.production / nullif(f.area_ha, 0) as yield_t_ha,
    coalesce(r.tonnes_ok, true) as tonnes_ok
from apy_flagged f
left join crop_ref r using (crop)
left join crop_group g using (crop)
where f.crop_year between 1997 and 2019
  and f.production is not null
  and f.area_ha > 0
  and not f.area_outlier;

-- 8. Rainfall: long format + monsoon (Jun-Sep) total per subdivision-year,
--    with departure from the 1961-2010 average (the base IMD uses for its
--    long period average).
create or replace table rain_raw as
select * from read_csv('data/raw/imd_subdivision_rainfall_1915_2015.csv', header = true);

create or replace table rain_monsoon as
with m as (
    select SUBDIVISION as subdivision, YEAR as yr, JUN + JUL + AUG + SEP as jjas_mm,
           JAN+FEB+MAR+APR+MAY+JUN+JUL+AUG+SEP+OCT+NOV+DEC as annual_mm
    from rain_raw
), lpa as (
    select subdivision, avg(jjas_mm) as lpa_mm from m where yr between 1961 and 2010 group by 1
)
select m.*, l.lpa_mm, 100 * (m.jjas_mm - l.lpa_mm) / l.lpa_mm as departure_pct
from m join lpa l using (subdivision);

-- Subdivision -> state. Where a state has several subdivisions the plain
-- average is used, which is a simplification (it ignores relative area).
create or replace table subdiv_state as
select * from (values
    ('ASSAM & MEGHALAYA','Assam'),('ASSAM & MEGHALAYA','Meghalaya'),
    ('NAGA MANI MIZO TRIPURA','Nagaland'),('NAGA MANI MIZO TRIPURA','Manipur'),
    ('NAGA MANI MIZO TRIPURA','Mizoram'),('NAGA MANI MIZO TRIPURA','Tripura'),
    ('SUB HIMALAYAN WEST BENGAL & SIKKIM','West Bengal'),('SUB HIMALAYAN WEST BENGAL & SIKKIM','Sikkim'),
    ('GANGETIC WEST BENGAL','West Bengal'),('ORISSA','Odisha'),('JHARKHAND','Jharkhand'),
    ('BIHAR','Bihar'),('EAST UTTAR PRADESH','Uttar Pradesh'),('WEST UTTAR PRADESH','Uttar Pradesh'),
    ('UTTARAKHAND','Uttarakhand'),('HARYANA DELHI & CHANDIGARH','Haryana'),
    ('PUNJAB','Punjab'),('HIMACHAL PRADESH','Himachal Pradesh'),
    ('WEST RAJASTHAN','Rajasthan'),('EAST RAJASTHAN','Rajasthan'),
    ('EAST MADHYA PRADESH','Madhya Pradesh'),('GUJARAT REGION','Gujarat'),
    ('SAURASHTRA & KUTCH','Gujarat'),('KONKAN & GOA','Goa'),('KONKAN & GOA','Maharashtra'),
    ('MADHYA MAHARASHTRA','Maharashtra'),('MATATHWADA','Maharashtra'),('VIDARBHA','Maharashtra'),
    ('CHHATTISGARH','Chhattisgarh'),('COASTAL ANDHRA PRADESH','Andhra Pradesh + Telangana'),
    ('RAYALSEEMA','Andhra Pradesh + Telangana'),('TELANGANA','Andhra Pradesh + Telangana'),
    ('TAMIL NADU','Tamil Nadu'),('NORTH INTERIOR KARNATAKA','Karnataka'),
    ('SOUTH INTERIOR KARNATAKA','Karnataka'),('KERALA','Kerala')
) t(subdivision, state);

create or replace table rain_state as
select s.state, r.yr, avg(r.jjas_mm) as jjas_mm, avg(r.departure_pct) as departure_pct
from rain_monsoon r join subdiv_state s using (subdivision)
group by all;
