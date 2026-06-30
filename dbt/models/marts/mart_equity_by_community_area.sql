-- =========================================================================
-- HEADLINE MART: reliability KPIs per Chicago community area, overlaid with
-- ACS demographics. This is the table the Tableau equity dashboard reads.
-- Reliability events are attributed to community areas via the stop->area
-- spatial map (int_stop_community_area).
-- =========================================================================
with stop_area as (
    select stop_id, area_number from {{ ref('int_stop_community_area') }}
),

-- On-time performance attributed to areas via the stop the arrival happened at.
otp as (
    select
        sa.area_number,
        count(*)                                                    as n_arrivals,
        avg(ae.delay_sec)                                           as avg_delay_sec,
        round(100.0 * sum(case when ae.delay_sec
                 between -{{ var('otp_early_tolerance_sec') }}
                     and  {{ var('otp_late_tolerance_sec') }} then 1 else 0 end)
              / nullif(count(*), 0), 2)                             as on_time_pct
    from {{ ref('int_arrival_events') }} ae
    join stop_area sa using (stop_id)
    group by 1
),

-- Headway variability attributed to areas.
hw as (
    select
        sa.area_number,
        round((stddev_pop(h.observed_headway_sec)
               / nullif(avg(h.observed_headway_sec), 0))::numeric, 3) as headway_cv,
        round(100.0 * sum(case
                when abs(h.observed_headway_sec - h.scheduled_headway_sec)
                     <= 0.5 * h.scheduled_headway_sec then 1 else 0 end)
              / nullif(count(*), 0), 2)                               as headway_adherence_pct
    from {{ ref('int_headways') }} h
    join stop_area sa using (stop_id)
    where h.observed_headway_sec > 0 and h.observed_headway_sec < 7200
    group by 1
),

-- Ghost-bus rate per area: attribute each scheduled trip to every area its stops
-- touch, then rate = unobserved (trip,area) pairs / all (trip,area) pairs.
trip_area as (
    select distinct
        ot.trip_id, ot.service_date, ot.was_observed, sa.area_number
    from {{ ref('int_observed_trips') }} ot
    join {{ ref('int_scheduled_stop_times') }} ss
      on ss.trip_id = ot.trip_id and ss.service_date = ot.service_date
    join stop_area sa on sa.stop_id = ss.stop_id
),
ghost as (
    select
        area_number,
        count(*)                                          as n_scheduled_trip_area,
        round(100.0 * sum(case when was_observed then 0 else 1 end)
              / nullif(count(*), 0), 2)                   as ghost_bus_pct
    from trip_area
    group by 1
)

select
    d.area_number,
    d.community_name,
    d.total_population,
    d.median_household_income,
    d.pct_below_poverty,
    d.pct_no_vehicle,
    d.pct_black,
    d.pct_hispanic,
    d.pct_commute_transit,
    otp.n_arrivals,
    otp.on_time_pct,
    otp.avg_delay_sec,
    hw.headway_cv,
    hw.headway_adherence_pct,
    ghost.ghost_bus_pct,
    -- Composite reliability index (higher = better): OTP and adherence up,
    -- ghost rate down. Simple z-free 0-100 blend for dashboard ranking.
    round((0.5 * coalesce(otp.on_time_pct, 0)
         + 0.3 * coalesce(hw.headway_adherence_pct, 0)
         + 0.2 * (100 - coalesce(ghost.ghost_bus_pct, 0)))::numeric, 1)
                                                          as reliability_index
from {{ ref('dim_community_area') }} d
left join otp   on otp.area_number   = d.area_number
left join hw    on hw.area_number    = d.area_number
left join ghost on ghost.area_number = d.area_number
