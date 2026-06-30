{# Convenience macro: seconds between two tz-aware columns as a numeric expr. #}
{% macro epoch_diff(later_col, earlier_col) %}
    extract(epoch from ({{ later_col }} - {{ earlier_col }}))
{% endmacro %}
