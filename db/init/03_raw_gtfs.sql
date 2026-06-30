-- ---------------------------------------------------------------------------
-- GTFS static schedule tables (loaded by ingestion/gtfs_loader.py).
-- Mirrors the CTA GTFS feed: https://www.transitchicago.com/downloads/sch_data/
-- Only the columns the pipeline needs are typed strictly; rest kept as TEXT.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS raw.gtfs_routes (
    route_id        TEXT PRIMARY KEY,
    route_short_name TEXT,
    route_long_name TEXT,
    route_type      INTEGER,
    route_color     TEXT
);

CREATE TABLE IF NOT EXISTS raw.gtfs_trips (
    trip_id         TEXT PRIMARY KEY,
    route_id        TEXT,
    service_id      TEXT,
    shape_id        TEXT,
    direction_id    INTEGER,
    block_id        TEXT,
    trip_headsign   TEXT
);
CREATE INDEX IF NOT EXISTS ix_trips_route ON raw.gtfs_trips (route_id);
CREATE INDEX IF NOT EXISTS ix_trips_service ON raw.gtfs_trips (service_id);

CREATE TABLE IF NOT EXISTS raw.gtfs_stops (
    stop_id         TEXT PRIMARY KEY,
    stop_name       TEXT,
    stop_lat        DOUBLE PRECISION,
    stop_lon        DOUBLE PRECISION,
    geom            geometry(Point, 4326)
        GENERATED ALWAYS AS (ST_SetSRID(ST_MakePoint(stop_lon, stop_lat), 4326)) STORED
);
CREATE INDEX IF NOT EXISTS ix_stops_geom ON raw.gtfs_stops USING GIST (geom);

CREATE TABLE IF NOT EXISTS raw.gtfs_stop_times (
    trip_id         TEXT NOT NULL,
    stop_id         TEXT NOT NULL,
    stop_sequence   INTEGER NOT NULL,
    -- GTFS times can exceed 24:00:00; store as TEXT and seconds-from-noon-minus-12h.
    arrival_time    TEXT,
    departure_time  TEXT,
    arrival_sec     INTEGER,   -- seconds past midnight (can be > 86400)
    PRIMARY KEY (trip_id, stop_sequence)
);
CREATE INDEX IF NOT EXISTS ix_st_stop ON raw.gtfs_stop_times (stop_id);
CREATE INDEX IF NOT EXISTS ix_st_trip ON raw.gtfs_stop_times (trip_id);

CREATE TABLE IF NOT EXISTS raw.gtfs_calendar (
    service_id      TEXT PRIMARY KEY,
    monday INTEGER, tuesday INTEGER, wednesday INTEGER, thursday INTEGER,
    friday INTEGER, saturday INTEGER, sunday INTEGER,
    start_date DATE, end_date DATE
);

CREATE TABLE IF NOT EXISTS raw.gtfs_calendar_dates (
    service_id      TEXT NOT NULL,
    date            DATE NOT NULL,
    exception_type  INTEGER NOT NULL,  -- 1 = added, 2 = removed
    PRIMARY KEY (service_id, date)
);

CREATE TABLE IF NOT EXISTS raw.gtfs_feed_info (
    feed_version    TEXT,
    loaded_at       TIMESTAMPTZ NOT NULL DEFAULT now()
);
