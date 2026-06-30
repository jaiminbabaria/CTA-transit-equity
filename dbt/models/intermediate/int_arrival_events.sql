-- Resolve ACTUAL arrival time at each scheduled stop by spatial-temporal match.
--
-- Linkage: CTA's real-time trip id (tatripid) maps to the GTFS trip_id in the
-- current feed; we join on it. For each scheduled (trip, stop) we take the
-- vehicle ping for that trip nearest the stop within `stop_match_radius_m`, and
-- treat that ping's report time as the actual arrival. Delay = actual - sched.
--
-- Caveat (documented): tatripid<->trip_id linkage is feed-dependent; if a feed
-- breaks it, swap the join below for a per-(route,vehicle) spatial nearest-stop
-- reconstruction. Kept as a single join here for clarity and performance.
{% set radius = var('stop_match_radius_m') %}

with sched as (
    select * from {{ ref('int_scheduled_stop_times') }}
),
pings as (
    select vehicle_id, route_id, trip_id, reported_at, geom
    from {{ ref('stg_cta__vehicle_positions') }}
    where trip_id is not null
),
stops as (
    select stop_id, geom as stop_geom from {{ ref('stg_gtfs__stops') }}
),
candidates as (
    select
        sched.route_id,
        sched.trip_id,
        sched.service_date,
        sched.stop_id,
        sched.stop_sequence,
        sched.scheduled_arrival,
        p.vehicle_id,
        p.reported_at,
        st_distancesphere(p.geom, s.stop_geom) as dist_m,
        row_number() over (
            partition by sched.trip_id, sched.stop_sequence, sched.service_date
            order by st_distancesphere(p.geom, s.stop_geom)
        ) as rn
    from sched
    join stops s on s.stop_id = sched.stop_id
    join pings p
      on p.trip_id = sched.trip_id
     -- only consider pings within +/- 1h of the scheduled time to bound the join
     and p.reported_at between sched.scheduled_arrival - interval '60 minute'
                           and sched.scheduled_arrival + interval '60 minute'
    where st_distancesphere(p.geom, s.stop_geom) <= {{ radius }}
)
select
    route_id,
    trip_id,
    service_date,
    stop_id,
    stop_sequence,
    scheduled_arrival,
    reported_at                                            as actual_arrival,
    vehicle_id,
    dist_m,
    extract(epoch from (reported_at - scheduled_arrival))  as delay_sec
from candidates
where rn = 1
