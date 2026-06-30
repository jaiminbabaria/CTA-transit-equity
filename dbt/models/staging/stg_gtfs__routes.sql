select
    route_id,
    coalesce(route_short_name, route_id) as route_short_name,
    route_long_name,
    route_type,
    route_color
from {{ source('raw', 'gtfs_routes') }}
