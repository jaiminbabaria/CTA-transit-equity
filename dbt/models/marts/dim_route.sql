select
    r.route_id,
    r.route_short_name,
    r.route_long_name,
    r.route_color
from {{ ref('stg_gtfs__routes') }} r
