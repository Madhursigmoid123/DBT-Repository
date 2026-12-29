{#- Stop the label history (dim_label_config) before it changes anything if PG_LABEL_CONFIG
    is unusable. The other rules (total 100, priorities) are in tests/label_config_is_valid.sql. -#}
{% macro label_config_check() %}
    {%- if nightly_checks_apply() -%}
        {%- set r = run_query(
            "select count(*), count(distinct label_id) from " ~ latest_load(source('raw', 'pg_label_config'))
        ).rows[0] -%}
        {%- if r[0] == 0 -%}
            {{ exceptions.raise_compiler_error(
                "PG_LABEL_CONFIG is empty. Load every label, then run again. Nothing was changed.") }}
        {%- endif -%}
        {%- if r[1] != r[0] -%}
            {{ exceptions.raise_compiler_error(
                "PG_LABEL_CONFIG has a label more than once, or a row without a label (" ~ r[0]
                ~ " rows, " ~ r[1] ~ " labels) in its latest upload. Upload one full export."
                ~ " Nothing was changed.") }}
        {%- endif -%}
    {%- endif -%}
{% endmacro %}
