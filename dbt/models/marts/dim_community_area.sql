-- 77 Chicago community areas enriched with ACS demographics.
select
    ca.area_number,
    ca.community_name,
    ca.geom,
    acs.acs_year,
    acs.total_population,
    acs.median_household_income,
    acs.pct_below_poverty,
    acs.pct_no_vehicle,
    acs.pct_white,
    acs.pct_black,
    acs.pct_hispanic,
    acs.pct_asian,
    acs.pct_commute_transit
from {{ source('raw', 'community_areas') }} ca
left join {{ source('raw', 'acs_community_area') }} acs using (area_number)
