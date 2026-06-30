-- The set of transit "service dates" we actually have real-time data for.
-- Service day rolls at ~03:00 local (after-midnight trips belong to prior day),
-- so we shift early-morning pings back one calendar day before taking the date.
with pings as (
    select reported_at at time zone 'America/Chicago' as local_ts
    from {{ ref('stg_cta__vehicle_positions') }}
)
select distinct
    (case when extract(hour from local_ts) < 3
          then (local_ts - interval '3 hour')::date
          else local_ts::date end) as service_date
from pings
