-- Headway adherence per route per service date.
-- Two standard measures:
--   * headway_cv: coefficient of variation of observed headways (bunching/gapping).
--   * adherence_pct: share of observed headways within 50% of the scheduled headway.
with h as (
    select route_id, service_date, observed_headway_sec, scheduled_headway_sec
    from {{ ref('int_headways') }}
    where observed_headway_sec > 0 and observed_headway_sec < 7200  -- drop layovers/gaps > 2h
)
select
    route_id,
    service_date,
    count(*)                                       as n_headways,
    round(avg(observed_headway_sec)::numeric, 1)   as avg_headway_sec,
    round(avg(scheduled_headway_sec)::numeric, 1)  as avg_scheduled_headway_sec,
    round((stddev_pop(observed_headway_sec)
           / nullif(avg(observed_headway_sec), 0))::numeric, 3) as headway_cv,
    round(100.0 * sum(case
            when abs(observed_headway_sec - scheduled_headway_sec)
                 <= 0.5 * scheduled_headway_sec then 1 else 0 end)
          / nullif(count(*), 0), 2)                as adherence_pct
from h
group by 1, 2
