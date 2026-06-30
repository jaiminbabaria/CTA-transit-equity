"""
Download + load CTA GTFS static feed into raw.gtfs_* tables.
Feed: https://www.transitchicago.com/downloads/sch_data/google_transit.zip

Usage (inside container / Airflow):
    python gtfs_loader.py [path_or_url_to_zip]
Default pulls the live CTA feed. Truncate-and-load (full refresh) since the
static schedule is small and changes infrequently (every few weeks).
"""
from __future__ import annotations
import csv
import io
import sys
import zipfile
from datetime import datetime

import requests
import db

GTFS_URL = "https://www.transitchicago.com/downloads/sch_data/google_transit.zip"


def _gtfs_time_to_sec(t: str) -> int | None:
    if not t:
        return None
    try:
        h, m, s = (int(x) for x in t.split(":"))
        return h * 3600 + m * 60 + s
    except ValueError:
        return None


def _read(zf: zipfile.ZipFile, name: str):
    with zf.open(name) as f:
        yield from csv.DictReader(io.TextIOWrapper(f, "utf-8-sig"))


def load(source: str = GTFS_URL):
    if source.startswith("http"):
        print(f"[gtfs] downloading {source}")
        data = requests.get(source, timeout=120).content
    else:
        data = open(source, "rb").read()
    zf = zipfile.ZipFile(io.BytesIO(data))

    conn = db.connect()
    with conn.cursor() as cur:
        cur.execute("TRUNCATE raw.gtfs_routes, raw.gtfs_trips, raw.gtfs_stops, "
                    "raw.gtfs_stop_times, raw.gtfs_calendar, raw.gtfs_calendar_dates, "
                    "raw.gtfs_feed_info")
    conn.commit()

    routes = [(r["route_id"], r.get("route_short_name"), r.get("route_long_name"),
               int(r["route_type"]) if r.get("route_type") else None,
               r.get("route_color")) for r in _read(zf, "routes.txt")]
    db.insert_rows(conn, "raw.gtfs_routes",
                   ["route_id", "route_short_name", "route_long_name", "route_type", "route_color"],
                   routes)

    trips = [(t["trip_id"], t.get("route_id"), t.get("service_id"), t.get("shape_id"),
              int(t["direction_id"]) if t.get("direction_id") else None,
              t.get("block_id"), t.get("trip_headsign")) for t in _read(zf, "trips.txt")]
    db.insert_rows(conn, "raw.gtfs_trips",
                   ["trip_id", "route_id", "service_id", "shape_id", "direction_id", "block_id", "trip_headsign"],
                   trips)

    stops = [(s["stop_id"], s.get("stop_name"),
              float(s["stop_lat"]) if s.get("stop_lat") else None,
              float(s["stop_lon"]) if s.get("stop_lon") else None) for s in _read(zf, "stops.txt")]
    db.insert_rows(conn, "raw.gtfs_stops",
                   ["stop_id", "stop_name", "stop_lat", "stop_lon"], stops)

    st = [(r["trip_id"], r["stop_id"], int(r["stop_sequence"]),
           r.get("arrival_time"), r.get("departure_time"),
           _gtfs_time_to_sec(r.get("arrival_time"))) for r in _read(zf, "stop_times.txt")]
    db.insert_rows(conn, "raw.gtfs_stop_times",
                   ["trip_id", "stop_id", "stop_sequence", "arrival_time", "departure_time", "arrival_sec"],
                   st, on_conflict="ON CONFLICT (trip_id, stop_sequence) DO NOTHING")

    cal = [(c["service_id"], *(int(c[d]) for d in
            ["monday","tuesday","wednesday","thursday","friday","saturday","sunday"]),
            datetime.strptime(c["start_date"], "%Y%m%d").date(),
            datetime.strptime(c["end_date"], "%Y%m%d").date())
           for c in _read(zf, "calendar.txt")]
    db.insert_rows(conn, "raw.gtfs_calendar",
                   ["service_id","monday","tuesday","wednesday","thursday","friday",
                    "saturday","sunday","start_date","end_date"], cal)

    if "calendar_dates.txt" in zf.namelist():
        cd = [(c["service_id"], datetime.strptime(c["date"], "%Y%m%d").date(),
               int(c["exception_type"])) for c in _read(zf, "calendar_dates.txt")]
        db.insert_rows(conn, "raw.gtfs_calendar_dates",
                       ["service_id","date","exception_type"], cd,
                       on_conflict="ON CONFLICT (service_id, date) DO NOTHING")

    db.insert_rows(conn, "raw.gtfs_feed_info", ["feed_version"],
                   [(f"loaded_{datetime.utcnow():%Y%m%dT%H%M%S}",)])
    print(f"[gtfs] loaded routes={len(routes)} trips={len(trips)} stops={len(stops)} stop_times={len(st)}")
    conn.close()


if __name__ == "__main__":
    load(sys.argv[1] if len(sys.argv) > 1 else GTFS_URL)
