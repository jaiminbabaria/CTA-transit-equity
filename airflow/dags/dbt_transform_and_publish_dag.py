"""
Core transform + validate + publish DAG (hourly).

Flow:
  dbt_deps_seed
    -> dbt_run_staging_intermediate   (views + ephemeral; cheap)
    -> ge_pre_mart_gate               (data-quality gate on real-time inputs)
    -> dbt_run_marts                  (build fact/equity tables)
    -> dbt_test                       (schema + range tests)
    -> ge_marts_publication_gate      (data-quality gate on the equity mart)
    -> publish_marts                  (refresh published.* views Tableau reads)

The two Great Expectations checkpoints GATE the pipeline: if `pre_mart_gate`
fails, marts are not rebuilt; if `marts_publication_gate` fails, `publish_marts`
does not run and Tableau keeps the last known-good published views.
A `checkpoint_result.success` of False raises, failing the task by design.
"""
from __future__ import annotations
from datetime import datetime
from airflow import DAG
from airflow.operators.bash import BashOperator
from airflow.operators.python import PythonOperator

DBT_DIR = "/opt/airflow/dbt"
GE_DIR = "/opt/airflow/great_expectations"
DBT = f"cd {DBT_DIR} && dbt"


def run_ge_checkpoint(checkpoint_name: str, **_):
    """Run a GE checkpoint; raise (fail the task) if validation fails."""
    import great_expectations as gx
    context = gx.get_context(context_root_dir=GE_DIR)
    result = context.run_checkpoint(checkpoint_name=checkpoint_name)
    if not result["success"]:
        raise ValueError(f"Great Expectations checkpoint '{checkpoint_name}' FAILED "
                         f"-- blocking downstream. See data docs.")
    print(f"GE checkpoint '{checkpoint_name}' passed.")


with DAG(
    dag_id="dbt_transform_and_publish",
    description="dbt transforms gated by Great Expectations, then publish to BI",
    start_date=datetime(2024, 1, 1),
    schedule="@hourly",
    catchup=False,
    default_args={"retries": 1},
    tags=["dbt", "transform", "quality"],
) as dag:

    deps_seed = BashOperator(
        task_id="dbt_deps_seed",
        bash_command=f"{DBT} deps && {DBT} seed --full-refresh",
    )

    run_staging = BashOperator(
        task_id="dbt_run_staging_intermediate",
        bash_command=f"{DBT} run --select staging+ --exclude marts",
    )

    pre_gate = PythonOperator(
        task_id="ge_pre_mart_gate",
        python_callable=run_ge_checkpoint,
        op_kwargs={"checkpoint_name": "pre_mart_gate"},
    )

    run_marts = BashOperator(
        task_id="dbt_run_marts",
        bash_command=f"{DBT} run --select marts",
    )

    dbt_test = BashOperator(
        task_id="dbt_test",
        bash_command=f"{DBT} test",
    )

    publication_gate = PythonOperator(
        task_id="ge_marts_publication_gate",
        python_callable=run_ge_checkpoint,
        op_kwargs={"checkpoint_name": "marts_publication_gate"},
    )

    publish = BashOperator(
        task_id="publish_marts",
        bash_command=f"{DBT} run-operation publish_marts",
    )

    deps_seed >> run_staging >> pre_gate >> run_marts >> dbt_test >> publication_gate >> publish
