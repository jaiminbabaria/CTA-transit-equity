-- Map each GTFS stop to the Chicago community area whose polygon contains it.
-- Spatial point-in-polygon join (both in EPSG:4326).
select
    s.stop_id,
    ca.area_number,
    ca.community_name
from {{ ref('stg_gtfs__stops') }} s
join {{ source('raw', 'community_areas') }} ca
  on st_contains(ca.geom, s.geom)
