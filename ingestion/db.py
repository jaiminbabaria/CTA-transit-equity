"""Thin psycopg2 connection helper shared across ingestion scripts."""
import os
import time
import psycopg2
from psycopg2.extras import execute_values, register_uuid

register_uuid()  # let psycopg2 adapt uuid.UUID -> Postgres uuid natively

def connect(retries: int = 10, delay: float = 3.0):
    last = None
    for _ in range(retries):
        try:
            return psycopg2.connect(
                host=os.environ.get("PG_HOST", "db"),
                port=os.environ.get("PG_PORT", "5432"),
                dbname=os.environ.get("PG_DATABASE", "cta"),
                user=os.environ.get("PG_USER", "cta"),
                password=os.environ.get("PG_PASSWORD", "cta"),
            )
        except psycopg2.OperationalError as e:  # db not up yet
            last = e
            time.sleep(delay)
    raise last

def insert_rows(conn, table: str, columns: list[str], rows: list[tuple],
                on_conflict: str = "") -> int:
    """Bulk insert with optional ON CONFLICT clause. Returns row count attempted."""
    if not rows:
        return 0
    cols = ", ".join(columns)
    sql = f"INSERT INTO {table} ({cols}) VALUES %s {on_conflict}"
    with conn.cursor() as cur:
        execute_values(cur, sql, rows, page_size=500)
    conn.commit()
    return len(rows)
