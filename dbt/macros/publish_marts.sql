{#
  publish_marts: expose marts to BI by (re)creating views in the `published`
  schema. Airflow calls this ONLY after the Great Expectations checkpoint on the
  marts passes — so a failed data-quality gate leaves the last good `published`
  views in place and Tableau never sees bad data.
#}
{% macro publish_marts() %}
  {% set sql %}
    create schema if not exists published;
    create or replace view published.equity_by_community_area as
        select * from {{ ref('mart_equity_by_community_area') }};
    create or replace view published.on_time_performance as
        select * from {{ ref('fct_on_time_performance') }};
    create or replace view published.headway_adherence as
        select * from {{ ref('fct_headway_adherence') }};
    create or replace view published.ghost_bus as
        select * from {{ ref('fct_ghost_bus') }};
    create or replace view published.dim_route as
        select * from {{ ref('dim_route') }};
  {% endset %}
  {% do run_query(sql) %}
  {% do log("published.* views refreshed", info=True) %}
{% endmacro %}
