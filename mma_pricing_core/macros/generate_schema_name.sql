{#-
  Which schema a model is built in: the +schema set for its folder in dbt_project.yml
  (CURATED, PRESENTATION), used exactly as written. By default dbt would put the target's
  schema in front (DEV_CURATED). Each environment has its own database, so the schema
  names are the same in all of them.
-#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
