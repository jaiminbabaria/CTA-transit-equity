FROM apache/airflow:2.9.3-python3.11

USER root
RUN apt-get update && apt-get install -y --no-install-recommends \
    libpq-dev gcc curl && rm -rf /var/lib/apt/lists/*

USER airflow
# Pin analytics deps alongside Airflow. dbt + GE + spatial loaders.
RUN pip install --no-cache-dir \
    dbt-postgres==1.8.2 \
    great-expectations==0.18.19 \
    "sqlalchemy<2.0" \
    requests==2.32.3 \
    psycopg2-binary==2.9.9 \
    python-dateutil==2.9.0.post0
