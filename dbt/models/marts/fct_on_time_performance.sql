-- On-time performance per route per service date.
-- On-time := delay within [-early_tol, +late_tol]. Early/late split reported too.
{% set early = var('otp_early_tolerance_sec') %}
{% set late  = var('otp_late_tolerance_sec') %}

with events as (
    select route_id, service_date, delay_sec
    from {{ ref('int_arrival_events') }}
)
select
    route_id,
    service_date,
    count(*)                                                   as n_arrivals,
    avg(delay_sec)                                             as avg_delay_sec,
    percentile_cont(0.5) within group (order by delay_sec)     as median_delay_sec,
    sum(case when delay_sec between -{{ early }} and {{ late }} then 1 else 0 end) as n_on_time,
    sum(case when delay_sec < -{{ early }} then 1 else 0 end)  as n_early,
    sum(case when delay_sec > {{ late }} then 1 else 0 end)    as n_late,
    round(100.0 * sum(case when delay_sec between -{{ early }} and {{ late }} then 1 else 0 end)
          / nullif(count(*), 0), 2)                            as on_time_pct
from events
group by 1, 2
