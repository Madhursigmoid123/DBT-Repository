{#- The rows of the latest upload of a landing table that keeps every upload
    (PG_LABEL_CONFIG, PG_NIGHTLY_ALLOCATION). Each upload is a full list, and Snowflake gives
    all its rows the same LOADED_AT (the column's default), so the newest LOADED_AT is the
    current list. Earlier uploads stay in the table and are not used.
    Use it after "from": from {{ latest_load(source('raw', 'pg_label_config')) }} as c -#}
{% macro latest_load(relation) -%}
    (select * from {{ relation }} qualify loaded_at = max(loaded_at) over ())
{%- endmacro %}
