"""
Seed a SMALL synthetic dataset so the full pipeline (dbt + GE + publish) runs
end-to-end without a live CTA API key. Inserts:
  - 77 trivial community-area squares + ACS rows (so the marts gate's row=77 holds)
  - 2 routes, a handful of trips/stops/stop_times, a permissive calendar
  - vehicle pings placed near stops at small time offsets (=> non-zero OTP, headways)
  - deliberately omits pings for some trips (=> non-zero ghost-bus rate)

Run inside any container that has the PG_* env vars set, e.g.:
    docker compose exec airflow-scheduler bash -lc \
      "cd /opt/airflow && python /opt/airflow/ingestion/../scripts/generate_synthetic_data.py"
(or copy this file somewhere importable; it only needs psycopg2 + PG_* env.)
"""
from __future__ import annotations
import os
import uuid
import random
from datetime import datetime, timedelta, timezone

import psycopg2
from psycopg2.extras import execute_values, register_uuid

register_uuid()

random.seed(7)
# DST-aware Chicago tz so synthetic ping timestamps line up with the dbt models,
# which localize scheduled times via `AT TIME ZONE 'America/Chicago'` (DST-aware).
# Using a fixed -06:00 here would inject a phantom 1-hour delay in summer (CDT).
from zoneinfo import ZoneInfo
CHI_TZ = ZoneInfo("America/Chicago")


def conn():
    return psycopg2.connect(
        host=os.environ.get("PG_HOST", "db"), port=os.environ.get("PG_PORT", "5432"),
        dbname=os.environ.get("PG_DATABASE", "cta"), user=os.environ.get("PG_USER", "cta"),
        password=os.environ.get("PG_PASSWORD", "cta"))


def main():
    c = conn()
    cur = c.cursor()
    cur.execute("TRUNCATE raw.vehicle_positions, raw.predictions, raw.poll_log, "
                "raw.gtfs_routes, raw.gtfs_trips, raw.gtfs_stops, raw.gtfs_stop_times, "
                "raw.gtfs_calendar, raw.gtfs_calendar_dates, raw.community_areas, "
                "raw.acs_community_area RESTART IDENTITY CASCADE")

    # --- 77 community-area squares tiling a grid over Chicago-ish bbox ---
    base_lat, base_lon = 41.70, -87.85
    areas = []
    for i in range(77):
        row, col = divmod(i, 9)
        lat0 = base_lat + row * 0.04
        lon0 = base_lon + col * 0.04
        poly = (f"POLYGON(({lon0} {lat0},{lon0+0.04} {lat0},"
                f"{lon0+0.04} {lat0+0.04},{lon0} {lat0+0.04},{lon0} {lat0}))")
        areas.append((i + 1, f"Area {i+1}", poly, lat0 + 0.02, lon0 + 0.02))
    for area_no, name, poly, _, _ in areas:
        cur.execute(
            "INSERT INTO raw.community_areas (area_number, community_name, geom) "
            "VALUES (%s,%s, ST_Multi(ST_SetSRID(ST_GeomFromText(%s),4326)))",
            (area_no, name, poly))
    acs = [(a[0], 2022, random.randint(8000, 60000), random.uniform(20000, 130000),
            random.uniform(5, 35), random.uniform(5, 45), random.uniform(0, 90),
            random.uniform(0, 90), random.uniform(0, 60), random.uniform(2, 18),
            random.uniform(5, 40)) for a in areas]
    execute_values(cur,
        "INSERT INTO raw.acs_community_area (area_number, acs_year, total_population, "
        "median_household_income, pct_below_poverty, pct_no_vehicle, pct_white, pct_black, "
        "pct_hispanic, pct_asian, pct_commute_transit) VALUES %s", acs)

    # --- GTFS: 2 routes, stops at area centroids, trips every 10 min ---
    cur.execute("INSERT INTO raw.gtfs_routes VALUES ('R1','1','North-South Demo',3,'cc0000'),"
                "('R2','2','East-West Demo',3,'0000cc')")
    cur.execute("INSERT INTO raw.gtfs_calendar VALUES "
                "('WEEK',1,1,1,1,1,1,1,'2024-01-01','2030-12-31')")

    stops = []
    for area_no, _, _, clat, clon in areas[:12]:           # 12 stops on each route
        stops.append((f"S{area_no}", f"Stop {area_no}", clat, clon))
    execute_values(cur, "INSERT INTO raw.gtfs_stops (stop_id, stop_name, stop_lat, stop_lon) "
                        "VALUES %s", stops)

    service_date = datetime(2024, 6, 10)                    # a Monday
    trips, stop_times, pings = [], [], []
    for route, rstops in (("R1", stops[:6]), ("R2", stops[6:12])):
        for trip_n in range(12):                            # 12 trips/route
            trip_id = f"{route}_T{trip_n}"
            trips.append((trip_id, route, "WEEK", None, trip_n % 2, None, "Demo"))
            depart = 6 * 3600 + trip_n * 600                # from 06:00, every 10 min
            # ~30% of trips are "ghosts": scheduled but no pings emitted
            is_ghost = (trip_n % 10 in (3, 7, 9))
            for seq, (sid, _, slat, slon) in enumerate(rstops):
                arr_sec = depart + seq * 120
                stop_times.append((trip_id, sid, seq, None, None, arr_sec))
                if not is_ghost:
                    sched = service_date + timedelta(seconds=arr_sec)
                    jitter = random.randint(-90, 480)        # mostly on-time, some late
                    rep = (sched + timedelta(seconds=jitter)).replace(tzinfo=CHI_TZ)
                    pings.append((f"V{route}{trip_n}", rep, slat + random.uniform(-1e-4, 1e-4),
                                  slon + random.uniform(-1e-4, 1e-4), 90, route,
                                  trip_n, seq * 1000.0, "Demo", jitter > 300, trip_id,
                                  None, None, uuid.uuid4()))
    execute_values(cur, "INSERT INTO raw.gtfs_trips (trip_id, route_id, service_id, shape_id, "
                        "direction_id, block_id, trip_headsign) VALUES %s", trips)
    execute_values(cur, "INSERT INTO raw.gtfs_stop_times (trip_id, stop_id, stop_sequence, "
                        "arrival_time, departure_time, arrival_sec) VALUES %s", stop_times)
    execute_values(cur, "INSERT INTO raw.vehicle_positions (vid, tmstmp, lat, lon, heading, "
                        "route_id, pattern_id, pattern_dist, destination, delayed, trip_id, "
                        "block_id, zone, poll_batch_id) VALUES %s", pings,
                   page_size=500)
    c.commit()
    print(f"Synthetic seed complete: {len(areas)} areas, {len(trips)} trips, "
          f"{len(stop_times)} stop_times, {len(pings)} pings.")
    c.close()


if __name__ == "__main__":
    main()
