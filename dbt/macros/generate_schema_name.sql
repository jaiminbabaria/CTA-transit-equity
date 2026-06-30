{#
  Use custom schema names verbatim (raw / staging / marts) instead of dbt's
  default "<target_schema>_<custom_schema>" prefixing. This keeps physical schema
  names aligned with the init SQL (db/init/*) and the Great Expectations
  checkpoints, which reference `staging.*` and `marts.*` directly.
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
