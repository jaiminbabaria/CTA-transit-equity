-- Enable PostGIS and create logical schemas + the Airflow metadata DB.
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS postgis_topology;

CREATE SCHEMA IF NOT EXISTS raw;       -- landing zone: poller + GTFS + ACS
CREATE SCHEMA IF NOT EXISTS staging;   -- dbt staging
CREATE SCHEMA IF NOT EXISTS marts;     -- dbt marts (Tableau reads here)

-- Separate metadata database for Airflow (same server, isolated).
-- Created idempotently via DO block since CREATE DATABASE has no IF NOT EXISTS.
SELECT 'CREATE DATABASE airflow'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'airflow')\gexec

DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'airflow') THEN
    CREATE ROLE airflow LOGIN PASSWORD 'airflow';
  END IF;
END$$;
GRANT ALL PRIVILEGES ON DATABASE airflow TO airflow;
