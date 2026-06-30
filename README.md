# CTA Transit Equity & Reliability Pipeline

A transit-reliability data pipeline for Chicago: it polls the **CTA Bus Tracker
API** every 60s, joins it against the **GTFS** schedule in **PostGIS**, models
on-time performance / headway adherence / ghost-bus rates with **dbt**, overlays
**ACS** demographics across Chicago's **77 community areas**, gates publication
with **Great Expectations**, and exposes clean views for a **Tableau** dashboard.
Batch orchestration runs on **Airflow**; everything is **Dockerized**.

```
CTA Bus Tracker API ──(60s poll, poller container)──┐
                                                     ▼
GTFS static feed ──(weekly, Airflow)──►  PostGIS  (raw schema)
ACS + community areas ─(weekly, Airflow)─►   │
                                             ▼
                       dbt: staging ► intermediate ► marts
                                             │
                       Great Expectations gates (pre-mart + publication)
                                             ▼
                       published.* views  ──►  Tableau dashboard
```

## Architecture decisions (read this first)

- **The 60s poll is a dedicated service, not an Airflow DAG.** Airflow's
  scheduler is unreliable below ~1-minute cadence (scheduler loop + executor
  latency + min file-process interval). The `poller` container runs the tight
  loop and writes raw events; Airflow orchestrates the **batch** layers (GTFS/ACS
  loads, dbt, validation) on sane schedules. This is the correct separation of
  concerns and is what you'd defend in a design review.
- **Great Expectations gates publication, literally.** dbt builds marts into the
  `marts` schema, but Tableau only reads the `published.*` views. Those views are
  refreshed by the `publish_marts` step which runs **only after** the marts GE
  checkpoint passes. A failed data-quality gate leaves the last known-good
  `published` views untouched — bad data never reaches the dashboard.
- **Timezones are handled explicitly.** GTFS times can exceed `24:00:00`
  (after-midnight trips); the service day rolls at ~03:00 local. Scheduled times
  are localized via `AT TIME ZONE 'America/Chicago'` (DST-aware) and the poller
  stores CTA timestamps as DST-aware Chicago time. Getting this wrong silently
  injects a 1-hour delay in summer.

## Layout

```
db/init/            PostGIS schema: raw (realtime + gtfs + geo/acs), staging, marts
ingestion/          poller.py (60s loop), cta_bus_tracker.py (API client),
                    gtfs_loader.py, acs_loader.py  (+ Dockerfile)
dbt/                staging ► intermediate ► marts; tests; publish_marts macro
great_expectations/ raw_realtime_suite + marts_equity_suite; two gating checkpoints
airflow/            gtfs_acs_load (weekly) + dbt_transform_and_publish (hourly) DAGs
scripts/            generate_synthetic_data.py (demo without a live API key)
analysis/           equity_correlation.sql
tableau/            dashboard connection + build guide
```

### Key models
| Layer | Model | What it computes |
|---|---|---|
| intermediate | `int_arrival_events` | Spatial-temporal match of vehicle pings to scheduled stops → actual arrival + delay |
| intermediate | `int_headways` | Observed vs scheduled headways via `LAG` window function |
| intermediate | `int_observed_trips` | Whether each scheduled trip was actually seen (ghost detection) |
| marts | `fct_on_time_performance` | OTP %, avg/median delay, early/late split per route/day |
| marts | `fct_headway_adherence` | Headway CV (bunching) + % within 50% of scheduled |
| marts | `fct_ghost_bus` | Ghost-trip rate per route/day |
| marts | `mart_equity_by_community_area` | **Headline:** reliability KPIs × ACS demographics for all 77 areas |

## Quick start

```bash
cp .env.example .env          # add your CTA_API_KEY (and CENSUS_API_KEY for ACS)
make up                       # build + start db, poller, airflow (web on :8080)
```

In the Airflow UI (http://localhost:8080, admin/admin) unpause:
- `gtfs_acs_load` → trigger once to load schedule + community areas + ACS
- `dbt_transform_and_publish` → builds marts, runs GE gates, publishes views

Then point Tableau at the `published` schema (see `tableau/README.md`).

### Try it without a CTA API key
```bash
make up
make seed-synthetic           # loads a small synthetic dataset
make dbt-build && make dbt-test && make ge-marts
docker compose exec airflow-scheduler bash -lc \
  "cd /opt/airflow/dbt && dbt run-operation publish_marts"
```

## Validation status
The dbt project + Great Expectations gates have been run end-to-end against a
real PostgreSQL 16 / PostGIS 3.4 instance with the synthetic dataset:
13 models build, **26 dbt tests pass**, and **both GE checkpoints pass**
(`pre_mart_gate`, `marts_publication_gate`). See `scripts/generate_synthetic_data.py`.

## "Hosting" — what's realistic
This repo runs locally with `docker compose up`. To host it as a live service:
- **Compute:** run the same Compose stack on a cloud VM (e.g. a small EC2/GCE
  box). Open `:8080` (Airflow) behind auth; keep Postgres private.
- **Managed alternative:** Postgres→RDS/Cloud SQL (enable PostGIS), Airflow→MWAA/
  Composer, poller→a small always-on container (ECS/Cloud Run service).
- **Tableau:** Tableau Public can't reach a private DB. Either expose Postgres on
  a reachable host, or publish a Tableau **extract** of the `published` views.

## Caveats / honest limitations
- `tatripid` ↔ GTFS `trip_id` linkage is feed-dependent; if a feed breaks it,
  swap the join in `int_arrival_events` for a per-(route,vehicle) spatial
  nearest-stop reconstruction (noted in the model).
- ACS tract→community-area aggregation ships as a small stub crosswalk
  (`dbt/seeds/tract_community_area_xwalk.csv`); replace with the full CMAP/Chicago
  Data Portal lookup for production demographics.
- The `reliability_index` blend (0.5·OTP + 0.3·adherence + 0.2·(100−ghost)) is a
  presentation convenience, not a validated transit metric — tune as needed.
