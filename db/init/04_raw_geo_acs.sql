-- ---------------------------------------------------------------------------
-- Geography + demographics.
--   community_areas : Chicago's 77 official community areas (polygons)
--   acs_community_area : ACS 5-year estimates joined to those 77 areas
-- Loaded by ingestion/acs_loader.py. There are exactly 77 community areas.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS raw.community_areas (
    area_number     INTEGER PRIMARY KEY,    -- 1..77
    community_name  TEXT NOT NULL,
    geoid_tracts    TEXT[],                 -- census tracts comprising the area
    geom            geometry(MultiPolygon, 4326) NOT NULL
);
CREATE INDEX IF NOT EXISTS ix_ca_geom ON raw.community_areas USING GIST (geom);

CREATE TABLE IF NOT EXISTS raw.acs_community_area (
    area_number             INTEGER PRIMARY KEY REFERENCES raw.community_areas(area_number),
    acs_year                INTEGER NOT NULL,
    total_population        INTEGER,
    median_household_income NUMERIC,
    pct_below_poverty       NUMERIC,
    pct_no_vehicle          NUMERIC,   -- households with no vehicle available
    pct_white               NUMERIC,
    pct_black               NUMERIC,
    pct_hispanic            NUMERIC,
    pct_asian               NUMERIC,
    pct_commute_transit     NUMERIC
);
