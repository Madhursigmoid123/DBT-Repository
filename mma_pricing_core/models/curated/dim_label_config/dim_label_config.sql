{{ config(
    materialized         = 'incremental',
    incremental_strategy = 'merge',
    unique_key           = ['label_id', 'valid_from'],
    merge_update_columns = ['valid_to', 'is_active'],
    full_refresh         = false,
    tags                 = ['segmentation']
) }}

{#-
  SCD Type 2 history of PG_LABEL_CONFIG: which percentages applied when.
  One row per label and version + is_active. Works like dim_nightly_allocation.

  Compares the latest upload of PG_LABEL_CONFIG (the full export of the app's
  pricing.label_config; earlier uploads stay there), by label, with the active rows here:
    - a tracked column (name, percentage, priority) changed: the old row is switched to
      is_active = FALSE (valid_to = now) and a new row is added with is_active = TRUE
    - an unchanged label: nothing happens, so a re-run adds nothing
    - label_id is the key. A renamed label_id is a deleted label plus a new one
    - a new label, or a deleted label that is back: a row is added with is_active = TRUE
    - a deleted label: its row is switched to is_active = FALSE. No row is ever deleted
  - is_active = TRUE for the percentages in force now, one row per label.
  - valid_from / valid_to are the times of the runs that opened / closed the row (UTC).
    Changes are seen only when this model runs, so run it with dim_household_labels.
  - merge_update_columns: existing rows can only have valid_to and is_active changed,
    so past versions are never overwritten.
  - full_refresh = false: --full-refresh is ignored for this model, protecting history.

  An empty PG_LABEL_CONFIG or a label listed twice stops the run before anything changes
  (label_config_check), so a half-loaded table can never close every label.
  tests/label_values_are_valid.sql reads this table too: households keep a deleted
  label, so every label that was ever here is a valid one.
-#}

{#- a change in any of these creates a new version -#}
{%- set tracked_cols = ['lable_name', 'label_percentage', 'priority'] -%}
{#- kept with the version, but a change in these alone does not create a new one -#}
{%- set other_cols = ['approved_by', 'approved_at', 'updated_at'] -%}
{%- set now_utc = "convert_timezone('UTC', current_timestamp())::timestamp_ntz" -%}

{{ label_config_check() }}

with config_rows as (
    select
        label_id,
        lable_name,
        label_percentage,
        priority,
        approved_by,
        approved_at,
        updated_at
    from {{ latest_load(source('raw', 'pg_label_config')) }}
),

new_rows as (
    -- labels that are new, or whose tracked columns changed
    select
        c.label_id,
        {% for col in tracked_cols + other_cols %}c.{{ col }},
        {% endfor %}{{ now_utc }} as valid_from,
        cast(null as timestamp_ntz) as valid_to,
        true as is_active
    from config_rows as c
    {% if is_incremental() %}
    left join {{ this }} as h
        on h.label_id = c.label_id
        and h.is_active
    where h.label_id is null
        {% for col in tracked_cols %}or c.{{ col }} is distinct from h.{{ col }}
        {% endfor %}
    {% endif %}
)

{% if is_incremental() %}
, deactivated as (
    -- active rows replaced by a new version, or whose label was deleted
    select
        h.label_id,
        {% for col in tracked_cols + other_cols %}h.{{ col }},
        {% endfor %}h.valid_from,
        {{ now_utc }} as valid_to,
        false as is_active
    from {{ this }} as h
    where h.is_active
      and (
          exists (select 1 from new_rows as n where n.label_id = h.label_id)
          or not exists (select 1 from config_rows as c where c.label_id = h.label_id)
      )
)
{% endif %}

select * from new_rows
{% if is_incremental() %}
union all
select * from deactivated
{% endif %}
