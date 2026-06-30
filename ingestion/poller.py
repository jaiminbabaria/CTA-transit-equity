"""
Long-running CTA real-time poller.

Every POLL_INTERVAL_SECONDS it pulls vehicle positions + predictions for the
configured routes and writes them to raw.vehicle_positions / raw.predictions,
plus an audit row per call in raw.poll_log.

This is the 60s real-time loop. It runs as its own container (see
docker-compose `poller` service) rather than as an Airflow DAG, because Airflow
is not designed for reliable sub-minute scheduling. Airflow handles the batch
transform/validation layers instead.
"""
from __future__ import annotations
import os
import time
import uuid
import signal
from datetime import datetime, timezone

from cta_bus_tracker import CTAClient
import db

POLL_INTERVAL = int(os.environ.get("POLL_INTERVAL_SECONDS", "60"))
ROUTES_ENV = os.environ.get("CTA_ROUTES", "").strip()
_running = True


def _chunk(seq, n):
    for i in range(0, len(seq), n):
        yield seq[i:i + n]


def _stop(*_):
    global _running
    _running = False
    print("[poller] shutdown signal received, finishing current cycle...")


def write_vehicles(conn, rows, batch_id):
    cols = ["vid", "tmstmp", "lat", "lon", "heading", "route_id", "pattern_id",
            "pattern_dist", "destination", "delayed", "trip_id", "block_id",
            "zone", "poll_batch_id"]
    tuples = [tuple(r[c] for c in cols[:-1]) + (batch_id,)
              for r in rows if r["vid"] and r["tmstmp"] and r["lat"]]
    return db.insert_rows(
        conn, "raw.vehicle_positions", cols, tuples,
        on_conflict="ON CONFLICT (vid, tmstmp, route_id) DO NOTHING",
    )


def write_predictions(conn, rows, batch_id):
    cols = ["stop_id", "stop_name", "vid", "route_id", "destination",
            "prediction_type", "predicted_time", "generated_at", "countdown",
            "trip_id", "delayed", "poll_batch_id"]
    tuples = [tuple(r[c] for c in cols[:-1]) + (batch_id,)
              for r in rows if r["stop_id"] and r["predicted_time"]]
    return db.insert_rows(
        conn, "raw.predictions", cols, tuples,
        on_conflict="ON CONFLICT (stop_id, route_id, vid, predicted_time, generated_at) DO NOTHING",
    )


def log_poll(conn, batch_id, endpoint, status, n, error=None):
    db.insert_rows(
        conn, "raw.poll_log",
        ["poll_batch_id", "endpoint", "requested_at", "http_status", "n_records", "error"],
        [(batch_id, endpoint, datetime.now(timezone.utc), status, n, error)],
    )


def main():
    signal.signal(signal.SIGINT, _stop)
    signal.signal(signal.SIGTERM, _stop)

    client = CTAClient()
    conn = db.connect()

    routes = [r.strip() for r in ROUTES_ENV.split(",") if r.strip()]
    if not routes:
        print("[poller] no CTA_ROUTES set; discovering all routes from API")
        routes = client.get_routes()
    print(f"[poller] polling {len(routes)} routes every {POLL_INTERVAL}s")

    while _running:
        cycle_start = time.monotonic()
        v_total = p_total = 0
        # getvehicles/getpredictions allow up to 10 routes per request.
        for chunk in _chunk(routes, 10):
            batch_id = uuid.uuid4()
            try:
                status, vehicles = client.get_vehicles(chunk)
                n = write_vehicles(conn, vehicles, batch_id)
                v_total += n
                log_poll(conn, batch_id, "getvehicles", status, n)
            except Exception as e:  # never let one chunk kill the loop
                conn.rollback()
                log_poll(conn, batch_id, "getvehicles", -1, 0, str(e)[:500])
                print(f"[poller] vehicles error: {e}")

            batch_id = uuid.uuid4()
            try:
                status, preds = client.get_predictions(chunk)
                n = write_predictions(conn, preds, batch_id)
                p_total += n
                log_poll(conn, batch_id, "getpredictions", status, n)
            except Exception as e:
                conn.rollback()
                log_poll(conn, batch_id, "getpredictions", -1, 0, str(e)[:500])
                print(f"[poller] predictions error: {e}")

        elapsed = time.monotonic() - cycle_start
        print(f"[poller] {datetime.now().isoformat(timespec='seconds')} "
              f"vehicles={v_total} predictions={p_total} cycle={elapsed:.1f}s")
        # Sleep the remainder of the interval (account for request time).
        sleep_for = max(0.0, POLL_INTERVAL - elapsed)
        slept = 0.0
        while slept < sleep_for and _running:
            time.sleep(min(1.0, sleep_for - slept))
            slept += 1.0

    conn.close()
    print("[poller] stopped cleanly")


if __name__ == "__main__":
    main()
