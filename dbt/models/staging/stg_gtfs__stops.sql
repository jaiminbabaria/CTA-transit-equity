select stop_id, stop_name, stop_lat, stop_lon, geom
from {{ source('raw', 'gtfs_stops') }}
