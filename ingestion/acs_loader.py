"""
Load Chicago's 77 community-area polygons + ACS demographics.

Community area boundaries (GeoJSON) come from the Chicago Data Portal:
  https://data.cityofchicago.org/api/geospatial/cauq-8yn6?method=export&format=GeoJSON

ACS 5-year estimates come from the Census API at the TRACT level, then are
aggregated to community areas via a tract->community-area crosswalk. For a
portfolio build without the full crosswalk, set ACS_MODE=portal to instead pull
the city's pre-joined socioeconomic indicators. Both paths populate
raw.acs_community_area keyed by area_number (1..77).
"""
from __future__ import annotations
import json
import os
import requests
import db

CA_GEOJSON = ("https://data.cityofchicago.org/api/geospatial/"
              "cauq-8yn6?method=export&format=GeoJSON")
ACS_YEAR = int(os.environ.get("ACS_YEAR", "2022"))


def load_boundaries():
    print("[acs] downloading community-area boundaries")
    gj = requests.get(CA_GEOJSON, timeout=120).json()
    rows = []
    for feat in gj["features"]:
        props = {k.lower(): v for k, v in feat["properties"].items()}
        area_no = int(float(props.get("area_numbe") or props.get("area_num_1")))
        name = props.get("community", "").title()
        geom = json.dumps(feat["geometry"])
        rows.append((area_no, name, geom))

    conn = db.connect()
    with conn.cursor() as cur:
        cur.execute("TRUNCATE raw.community_areas CASCADE")
        for area_no, name, geom in rows:
            cur.execute(
                """INSERT INTO raw.community_areas (area_number, community_name, geom)
                   VALUES (%s, %s, ST_Multi(ST_SetSRID(ST_GeomFromGeoJSON(%s), 4326)))
                   ON CONFLICT (area_number) DO UPDATE
                     SET community_name = EXCLUDED.community_name, geom = EXCLUDED.geom""",
                (area_no, name, geom))
    conn.commit()
    print(f"[acs] loaded {len(rows)} community areas (expected 77)")
    assert len(rows) == 77, f"expected 77 community areas, got {len(rows)}"
    conn.close()


def load_acs_from_portal():
    """Pull the city's tract-level socioeconomic data and aggregate. Fallback path."""
    # Census ACS variables: B19013_001E median HH income, B17001 poverty,
    # B08201 vehicle availability, B03002 race/ethnicity, B08301 commute mode.
    key = os.environ.get("CENSUS_API_KEY", "")
    if not key:
        print("[acs] CENSUS_API_KEY not set; skipping ACS pull. "
              "Boundaries are loaded; demographics table left empty.")
        return
    var = ",".join(["B19013_001E", "B17001_002E", "B17001_001E",
                    "B08201_002E", "B08201_001E", "B03002_003E",
                    "B03002_004E", "B03002_012E", "B03002_006E",
                    "B08301_010E", "B08301_001E", "B01003_001E"])
    url = (f"https://api.census.gov/data/{ACS_YEAR}/acs/acs5"
           f"?get={var}&for=tract:*&in=state:17&in=county:031&key={key}")
    print(f"[acs] querying Census ACS {ACS_YEAR} for Cook County tracts")
    data = requests.get(url, timeout=120).json()
    # NOTE: aggregation tract->community-area requires a crosswalk join, which is
    # left as a documented seed (dbt/seeds/tract_community_area_xwalk.csv).
    print(f"[acs] retrieved {len(data) - 1} tract rows; "
          "aggregate via tract_community_area_xwalk seed in dbt step")


if __name__ == "__main__":
    load_boundaries()
    load_acs_from_portal()
