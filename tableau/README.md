# Tableau Dashboard — CTA Transit Equity & Reliability

Tableau is proprietary; the workbook (`.twbx`) is not generated programmatically.
This guide gets a dashboard connected to the **published** marts in minutes.

## 1. Connect
- Tableau Desktop / Public → **Connect → PostgreSQL**
- Server `localhost`, Port `5432` (or your host), Database `cta`
- Auth: user `cta`, password from your `.env`
- **Only read from the `published` schema.** Those views are refreshed by the
  Airflow `publish_marts` step *after* the Great Expectations gate passes, so the
  dashboard never shows data that failed validation.

## 2. Data sources (one per sheet family)
| Tableau data source | View |
|---|---|
| Equity map / scatter | `published.equity_by_community_area` |
| Route OTP trend | `published.on_time_performance` |
| Headway bunching | `published.headway_adherence` |
| Ghost-bus tracker | `published.ghost_bus` |

## 3. Suggested sheets
1. **Equity choropleth** — fill Chicago community areas by `reliability_index`.
   Tableau renders the polygons directly from the PostGIS `geom` column
   (spatial field). Tooltip: `on_time_pct`, `ghost_bus_pct`, `pct_no_vehicle`.
2. **Reliability vs. need scatter** — X = `median_household_income`,
   Y = `reliability_index`, size = `total_population`, color = `pct_no_vehicle`.
   A downward-sloping trend line is the headline equity finding.
3. **Ghost-bus leaderboard** — bar chart of `ghost_bus_pct` by route
   (`published.ghost_bus` joined to `published.dim_route`), filtered to a date.
4. **OTP trend** — line of `on_time_pct` over `service_date` per route.

## 4. Publishing
Publish to Tableau Public/Server. For auto-refresh, point an extract refresh at
the `published` schema on the same cadence as the Airflow DAG (hourly).

> Note: Tableau Public cannot connect to a private localhost DB. For a public
> portfolio link, either (a) host Postgres on a reachable cloud instance, or
> (b) export the `published` views to CSV/hyper and publish an extract.
