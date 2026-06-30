-- ---------------------------------------------------------------------------
-- Real-time landing tables written by the poller (ingestion/poller.py).
-- One row per (vehicle, poll timestamp). Geometry stored as 4326 points.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS raw.vehicle_positions (
    id              BIGSERIAL PRIMARY KEY,
    vid             TEXT        NOT NULL,          -- vehicle id
    tmstmp          TIMESTAMPTZ NOT NULL,          -- CTA report time (America/Chicago -> tz)
    lat             DOUBLE PRECISION NOT NULL,
    lon             DOUBLE PRECISION NOT NULL,
    heading         INTEGER,
    route_id        TEXT,                          -- "rt"
    pattern_id      INTEGER,                       -- "pid"
    pattern_dist    DOUBLE PRECISION,              -- "pdist" (ft along pattern)
    destination     TEXT,                          -- "des"
    delayed         BOOLEAN,                       -- "dly"
    trip_id         TEXT,                          -- "tatripid"
    block_id        TEXT,                          -- "tablockid"
    zone            TEXT,
    poll_batch_id   UUID        NOT NULL,          -- groups one poll cycle
    ingested_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    geom            geometry(Point, 4326)
        GENERATED ALWAYS AS (ST_SetSRID(ST_MakePoint(lon, lat), 4326)) STORED
);
CREATE INDEX IF NOT EXISTS ix_vp_route_time ON raw.vehicle_positions (route_id, tmstmp);
CREATE INDEX IF NOT EXISTS ix_vp_vid_time   ON raw.vehicle_positions (vid, tmstmp);
CREATE INDEX IF NOT EXISTS ix_vp_geom       ON raw.vehicle_positions USING GIST (geom);
-- Natural-key guard so re-polls don't duplicate the same report.
CREATE UNIQUE INDEX IF NOT EXISTS ux_vp_natural
    ON raw.vehicle_positions (vid, tmstmp, route_id);

CREATE TABLE IF NOT EXISTS raw.predictions (
    id              BIGSERIAL PRIMARY KEY,
    stop_id         TEXT        NOT NULL,          -- "stpid"
    stop_name       TEXT,                          -- "stpnm"
    vid             TEXT,
    route_id        TEXT        NOT NULL,          -- "rt"
    destination     TEXT,                          -- "des"
    prediction_type TEXT,                          -- "typ" A=arrival D=departure
    predicted_time  TIMESTAMPTZ NOT NULL,          -- "prdtm"
    generated_at    TIMESTAMPTZ NOT NULL,          -- "tmstmp"
    countdown       TEXT,                          -- "prdctdn" minutes or "DUE"
    trip_id         TEXT,                          -- "tatripid"
    delayed         BOOLEAN,                       -- "dly"
    poll_batch_id   UUID        NOT NULL,
    ingested_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_pred_stop_route ON raw.predictions (stop_id, route_id, generated_at);
CREATE UNIQUE INDEX IF NOT EXISTS ux_pred_natural
    ON raw.predictions (stop_id, route_id, vid, predicted_time, generated_at);

-- Audit of every poll cycle (used to compute API availability / coverage).
CREATE TABLE IF NOT EXISTS raw.poll_log (
    poll_batch_id   UUID PRIMARY KEY,
    endpoint        TEXT NOT NULL,
    requested_at    TIMESTAMPTZ NOT NULL,
    http_status     INTEGER,
    n_records       INTEGER,
    error           TEXT
);
