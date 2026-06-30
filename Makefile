.PHONY: up down logs init dbt-build dbt-test ge-marts seed-synthetic psql ps clean

up:            ## Build images and start the full stack
	docker compose up -d --build

down:          ## Stop the stack (keep volumes)
	docker compose down

clean:         ## Stop and remove volumes (DESTROYS data)
	docker compose down -v

logs:          ## Tail poller + scheduler logs
	docker compose logs -f poller airflow-scheduler

ps:
	docker compose ps

psql:          ## Open psql against the warehouse
	docker compose exec db psql -U cta -d cta

# --- run the analytics layer manually (Airflow does this on schedule) ---
dbt-build:
	docker compose exec airflow-scheduler bash -lc "cd /opt/airflow/dbt && dbt deps && dbt seed --full-refresh && dbt run"

dbt-test:
	docker compose exec airflow-scheduler bash -lc "cd /opt/airflow/dbt && dbt test"

ge-marts:
	docker compose exec airflow-scheduler bash -lc "cd /opt/airflow && python -c \"import great_expectations as gx; c=gx.get_context(context_root_dir='/opt/airflow/great_expectations'); r=c.run_checkpoint(checkpoint_name='marts_publication_gate'); print('PASS' if r['success'] else 'FAIL')\""

seed-synthetic: ## Load a small synthetic dataset to demo without a CTA API key
	docker compose exec airflow-scheduler bash -lc "cd /opt/airflow && PG_HOST=db python /opt/airflow/scripts/generate_synthetic_data.py"

help:
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-16s %s\n", $$1, $$2}'
