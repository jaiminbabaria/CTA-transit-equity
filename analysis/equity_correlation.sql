-- Ad-hoc analysis: does service reliability track community demographics?
-- Run against published.equity_by_community_area after a successful publish.
--
-- Spearman-style ranking comparison of reliability vs. income / car-free share.
with x as (
    select * from published.equity_by_community_area
    where on_time_pct is not null
)
select
    corr(reliability_index, median_household_income)  as corr_reliability_income,
    corr(reliability_index, pct_no_vehicle)           as corr_reliability_carfree,
    corr(ghost_bus_pct, pct_below_poverty)            as corr_ghost_poverty,
    corr(on_time_pct, pct_black)                       as corr_otp_pct_black
from x;

-- Worst-served high-need areas: low reliability AND high transit dependence.
select area_number, community_name, reliability_index, ghost_bus_pct,
       pct_no_vehicle, pct_commute_transit, median_household_income
from published.equity_by_community_area
where on_time_pct is not null
order by reliability_index asc, pct_no_vehicle desc
limit 15;
