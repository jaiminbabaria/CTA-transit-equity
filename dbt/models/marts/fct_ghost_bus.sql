-- Ghost-bus rate per route per service date.
-- Ghost trip := a scheduled trip for which no real-time vehicle was ever observed.
with t as (
    select route_id, service_date, was_observed
    from {{ ref('int_observed_trips') }}
)
select
    route_id,
    service_date,
    count(*)                                            as n_scheduled_trips,
    sum(case when was_observed then 0 else 1 end)       as n_ghost_trips,
    round(100.0 * sum(case when was_observed then 0 else 1 end)
          / nullif(count(*), 0), 2)                     as ghost_bus_pct
from t
group by 1, 2
