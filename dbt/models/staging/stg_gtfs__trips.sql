select trip_id, route_id, service_id, shape_id, direction_id, block_id, trip_headsign
from {{ source('raw', 'gtfs_trips') }}
