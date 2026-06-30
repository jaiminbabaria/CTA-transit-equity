-- Scheduled stop events. arrival_sec can exceed 86400 for after-midnight trips.
select
    trip_id,
    stop_id,
    stop_sequence,
    arrival_time,
    arrival_sec,
    (arrival_sec >= 86400) as is_next_day
from {{ source('raw', 'gtfs_stop_times') }}
where arrival_sec is not null
