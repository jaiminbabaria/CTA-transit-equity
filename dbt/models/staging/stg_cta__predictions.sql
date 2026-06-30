with src as (
    select * from {{ source('raw', 'predictions') }}
)
select
    stop_id,
    stop_name,
    route_id,
    vid              as vehicle_id,
    trip_id,
    prediction_type,
    predicted_time,
    generated_at,
    delayed
from src
