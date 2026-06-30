-- Cleaned vehicle pings. Dedupe defensively on the natural key (Postgres has no QUALIFY).
with src as (
    select * from {{ source('raw', 'vehicle_positions') }}
    where lat is not null and lon is not null
),
ranked as (
    select
        vid          as vehicle_id,
        route_id,
        tmstmp       as reported_at,
        lat, lon,
        pattern_id,
        pattern_dist,
        trip_id,
        block_id,
        destination,
        delayed,
        geom,
        row_number() over (
            partition by vid, tmstmp, route_id order by ingested_at
        ) as _rn
    from src
)
select vehicle_id, route_id, reported_at, lat, lon, pattern_id, pattern_dist,
       trip_id, block_id, destination, delayed, geom
from ranked
where _rn = 1
