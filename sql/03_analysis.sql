-- 03_analysis.sql
-- Each `q_` view answers one question and is exported to data/processed/.
-- Analysis window is 2002-2018. Every state (incl. Jharkhand, Chhattisgarh,
-- Uttarakhand) reports in all of those years. 2019 is left out because several
-- states jump in a way that looks like a reporting change rather than a real
-- harvest (Madhya Pradesh wheat +48% and its area +32% in a single year).

-- State x crop x year roll-up used by most queries and by the dashboard.
create or replace table state_crop_year as
select state, crop, crop_group, crop_year,
       sum(area_ha) as area_ha, sum(production) as production,
       sum(production) / sum(area_ha) as yield_t_ha
from crop_clean
where tonnes_ok and crop_year between 2002 and 2018
group by all;

create or replace table national_crop_year as
select crop, crop_group, crop_year,
       sum(area_ha) as area_ha, sum(production) as production,
       sum(production) / sum(area_ha) as yield_t_ha
from state_crop_year group by all;

-- Q1. Food grain output over time (cereals + pulses), million tonnes.
create or replace view q1_foodgrain_trend as
select crop_year,
       round(sum(production) filter (where crop = 'Rice')  / 1e6, 2) as rice_mt,
       round(sum(production) filter (where crop = 'Wheat') / 1e6, 2) as wheat_mt,
       round(sum(production) filter (where crop_group = 'Cereals' and crop not in ('Rice','Wheat')) / 1e6, 2) as coarse_cereals_mt,
       round(sum(production) filter (where crop_group = 'Pulses') / 1e6, 2) as pulses_mt,
       round(sum(area_ha) filter (where crop_group in ('Cereals','Pulses')) / 1e6, 2) as foodgrain_area_mha
from national_crop_year group by 1 order by 1;

-- Q2. Where did growth come from: more land or better yield?
-- Compares 3-year averages (2002-04 vs 2016-18) so a single good or bad
-- monsoon doesn't drive the answer. Log split: growth = area effect + yield effect.
create or replace view q2_growth_decomposition as
with p as (
    select crop, crop_group,
           avg(production) filter (where crop_year between 2002 and 2004) as prod_start,
           avg(production) filter (where crop_year between 2016 and 2018) as prod_end,
           avg(area_ha)    filter (where crop_year between 2002 and 2004) as area_start,
           avg(area_ha)    filter (where crop_year between 2016 and 2018) as area_end
    from national_crop_year group by all
)
select crop, crop_group,
       round(prod_end / 1e6, 2)                             as production_2016_18_mt,
       round(100 * (prod_end / prod_start - 1), 1)          as production_change_pct,
       round(100 * (area_end / area_start - 1), 1)          as area_change_pct,
       round(100 * ((prod_end / area_end) / (prod_start / area_start) - 1), 1) as yield_change_pct,
       round(100 * ln(area_end / area_start) / nullif(ln(prod_end / prod_start), 0), 0) as share_from_area_pct,
       round(100 * (power((prod_end / area_end) / (prod_start / area_start), 1.0 / 14) - 1), 2) as yield_cagr_pct
from p
where prod_end >= 1e6         -- crops with at least 1 MT of output
order by production_2016_18_mt desc;

-- Q3. Yield gap: if every state below the national median yield reached that
-- median, how much more rice / wheat would the same land produce?
create or replace view q3_yield_gap as
with s as (
    select state, crop, avg(area_ha) as area_ha, sum(production) / sum(area_ha) as yield_t_ha
    from state_crop_year
    where crop in ('Rice','Wheat') and crop_year between 2014 and 2018
    group by all
    having avg(area_ha) >= 100000      -- states with >= 1 lakh ha of the crop
), med as (
    select crop, median(yield_t_ha) as median_yield from s group by 1
)
select s.crop, s.state, round(s.area_ha / 1e6, 2) as area_mha,
       round(s.yield_t_ha, 2) as yield_t_ha, round(m.median_yield, 2) as median_yield_t_ha,
       round(greatest(m.median_yield - s.yield_t_ha, 0) * s.area_ha / 1e6, 2) as extra_mt_at_median
from s join med m using (crop)
order by s.crop, s.yield_t_ha desc;

-- Q4. Monsoon sensitivity. Kharif rice yield vs Jun-Sep rainfall departure,
-- 2002-2015 (the rainfall file ends in 2015). Yield is detrended per state with
-- a straight line so the long-run improvement doesn't hide the weather signal.
create or replace table kharif_rice as
select state, crop_year, sum(production) / sum(area_ha) as yield_t_ha, sum(area_ha) as area_ha
from crop_clean
where crop = 'Rice' and season in ('Kharif','Autumn','Winter')   -- Odisha/WB/Assam split kharif rice into autumn/winter
  and crop_year between 2002 and 2015
group by all;

create or replace table kharif_rice_detrended as
with fit as (
    select state, regr_slope(yield_t_ha, crop_year) as b, regr_intercept(yield_t_ha, crop_year) as a,
           avg(area_ha) as avg_area
    from kharif_rice group by 1 having count(*) = 14
)
select k.state, k.crop_year, k.yield_t_ha,
       100 * (k.yield_t_ha - (f.a + f.b * k.crop_year)) / (f.a + f.b * k.crop_year) as yield_dev_pct,
       r.departure_pct as rain_departure_pct, f.avg_area
from kharif_rice k
join fit f using (state)
join rain_state r on r.state = k.state and r.yr = k.crop_year;

create or replace view q4_monsoon_sensitivity as
select state,
       round(avg_area / 1e6, 2)                                   as kharif_rice_mha,
       round(corr(yield_dev_pct, rain_departure_pct), 2)          as correlation,
       round(regr_slope(yield_dev_pct, rain_departure_pct), 2)    as yield_pct_per_1pct_rain,
       round(min(yield_dev_pct), 1)                               as worst_year_dev_pct,
       arg_min(crop_year, yield_dev_pct)                          as worst_year
from kharif_rice_detrended
group by state, avg_area
having avg_area >= 300000
order by correlation desc;

-- Q5. Drought years. National kharif rice yield vs its 2002-2015 trend, with the
-- area-weighted monsoon departure across the mapped states.
create or replace view q5_drought_years as
with nat as (
    select k.crop_year, sum(r.yield_t_ha * r.area_ha) / sum(r.area_ha) as yield_t_ha,
           sum(k.rain_departure_pct * r.area_ha) / sum(r.area_ha) as rain_departure_pct
    from kharif_rice_detrended k
    join kharif_rice r using (state, crop_year)
    group by 1
), fit as (select regr_slope(yield_t_ha, crop_year) b, regr_intercept(yield_t_ha, crop_year) a from nat)
select crop_year, round(rain_departure_pct, 1) as rain_departure_pct,
       round(yield_t_ha, 3) as yield_t_ha,
       round(100 * (yield_t_ha - (a + b * crop_year)) / (a + b * crop_year), 1) as yield_vs_trend_pct
from nat, fit order by 1;

-- Q6. How concentrated is production? Share of national output from the top
-- 10% of districts, 2016-2018 average.
create or replace view q6_district_concentration as
with d as (
    select crop, state, district, sum(production) / 3 as prod   -- 3-year average, all seasons
    from crop_clean
    where crop in ('Rice','Wheat','Maize','Sugarcane','Gram','Soyabean','Potato','Arhar/Tur')
      and crop_year between 2016 and 2018
    group by all
), r as (
    select *, row_number() over (partition by crop order by prod desc) as rnk,
           count(*) over (partition by crop) as n
    from d
)
select crop, max(n) as districts_growing,
       round(100 * sum(prod) filter (where rnk <= ceil(n * 0.10)) / sum(prod), 1) as top10pct_share,
       arg_max(district || ' (' || state || ')', prod) as top_district
from r group by crop order by top10pct_share desc;

-- Q7. Crop mix by state: share of cropped area under the single biggest crop
-- (area-based, so cotton/coconut count here), 2016-2018.
create or replace view q7_crop_dependence as
with a as (
    select state, crop, sum(area_ha) / 3 as area_ha              -- 3-year average, all seasons
    from crop_clean
    where crop_year between 2016 and 2018 and crop not in ('Oilseeds total','other oilseeds')
    group by all
), t as (select state, sum(area_ha) as total from a group by 1 having sum(area_ha) >= 1e6)
select a.state, round(t.total / 1e6, 2) as cropped_area_mha,
       arg_max(a.crop, a.area_ha) as top_crop,
       round(100 * max(a.area_ha) / t.total, 1) as top_crop_share_pct,
       round(sum(power(100 * a.area_ha / t.total, 2)), 0) as hhi
from a join t using (state)
group by a.state, t.total
order by top_crop_share_pct desc;

-- Q8. Fastest yield gains by state for the two staples (CAGR 2002-04 -> 2016-18).
create or replace view q8_state_yield_growth as
with y as (
    select state, crop,
           sum(production) filter (where crop_year between 2002 and 2004) / sum(area_ha) filter (where crop_year between 2002 and 2004) as y0,
           sum(production) filter (where crop_year between 2016 and 2018) / sum(area_ha) filter (where crop_year between 2016 and 2018) as y1,
           avg(area_ha) filter (where crop_year between 2016 and 2018) as area_ha
    from state_crop_year where crop in ('Rice','Wheat') group by all
)
select crop, state, round(y0, 2) as yield_2002_04, round(y1, 2) as yield_2016_18,
       round(100 * (power(y1 / y0, 1.0 / 14) - 1), 2) as yield_cagr_pct
from y where area_ha >= 300000 and y0 > 0
order by crop, yield_cagr_pct desc;
