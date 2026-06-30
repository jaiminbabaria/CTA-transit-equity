"""
Weekly batch load of static reference data:
  - CTA GTFS schedule  -> raw.gtfs_*
  - Community-area polygons + ACS demographics -> raw.community_areas / raw.acs_*

These change infrequently, so a weekly full refresh is appropriate. Real-time
vehicle data is handled by the separate `poller` container, not here.
"""
from __future__ import annotations
from datetime import datetime
from airflow import DAG
from airflow.operators.bash import BashOperator

INGESTION = "/opt/airflow/ingestion"

with DAG(
    dag_id="gtfs_acs_load",
    description="Weekly GTFS + ACS reference data refresh",
    start_date=datetime(2024, 1, 1),
    schedule="@weekly",
    catchup=False,
    default_args={"retries": 2},
    tags=["ingestion", "batch"],
) as dag:

    load_gtfs = BashOperator(
        task_id="load_gtfs",
        bash_command=f"cd {INGESTION} && python gtfs_loader.py",
    )

    load_acs = BashOperator(
        task_id="load_community_areas_and_acs",
        bash_command=f"cd {INGESTION} && python acs_loader.py",
    )

    load_gtfs >> load_acs
