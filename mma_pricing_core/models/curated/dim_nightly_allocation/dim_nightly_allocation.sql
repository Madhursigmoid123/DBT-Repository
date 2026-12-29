{{ config(
    materialized         = 'incremental',
    incremental_strategy = 'merge',
    unique_key           = ['label', 'valid_from'],
    merge_update_columns = ['valid_to', 'is_active'],
    full_refresh         = false,
    tags                 = ['nightly']
) }}

{#-
  SCD Type 2 history of the nightly allocation: one row per label and version + is_active.
  Works like fact_household_label_history: new versions are added, old ones are kept.

  Reads the latest upload in PG_NIGHTLY_ALLOCATION (earlier ones stay there; the full
  export of the app's pricing.nightly_allocation, loaded by hand for now, later by
  S3 + Snowpipe) and compares it, by label, with the active rows here:
    - a tracked column changed (tracked_cols below): the old row is switched to
      is_active = FALSE (valid_to = now) and a new row is added with is_active = TRUE
    - an unchanged label: nothing happens, so a re-run adds nothing
    - a new label: a row is added with is_active = TRUE
    - a label missing from the file: its row is switched to is_active = FALSE
  - is_active = TRUE for the version in force now, one per label.
  - valid_from / valid_to are the times of the runs that opened / closed the row (UTC).
  - merge_update_columns: existing rows can only have valid_to and is_active changed,
    so past versions are never overwritten.
  - full_refresh = false: --full-refresh is ignored for this model, protecting history.

  An empty file, a label listed twice or an empty policy_sql stops the run before
  anything changes (nightly_check_allocation_file), so a half-loaded file can
  never close every label.
-#}

{#- a change in any of these creates a new version -#}
{%- set tracked_cols = ['policy_version', 'policy_sql'] -%}
{#- kept with the version, but a change in these alone does not create a new one -#}
{%- set other_cols = ['tree_hash', 'policy_name', 'approved_by', 'approved_at'] -%}
{%- set now_utc = "convert_timezone('UTC', current_timestamp())::timestamp_ntz" -%}

{{ nightly_check_allocation_file() }}

with file_rows as (
    select
        trim(label) as label,
        policy_version,
        policy_name,
        tree_hash,
        policy_sql,
        approved_by,
        approved_at
    from {{ latest_load(source('nightly', 'pg_nightly_allocation')) }}
),

new_rows as (
    -- labels that are new, or whose tracked columns changed
    select
        f.label,
        {% for c in tracked_cols + other_cols %}f.{{ c }},
        {% endfor %}{{ now_utc }} as valid_from,
        cast(null as timestamp_ntz) as valid_to,
        true as is_active
    from file_rows as f
    {% if is_incremental() %}
    left join {{ this }} as h
        on h.label = f.label
        and h.is_active
    where h.label is null
        {% for c in tracked_cols %}or f.{{ c }} is distinct from h.{{ c }}
        {% endfor %}
    {% endif %}
)

{% if is_incremental() %}
, deactivated as (
    -- active rows replaced by a new version, or whose label is no longer in the file
    select
        h.label,
        {% for c in tracked_cols + other_cols %}h.{{ c }},
        {% endfor %}h.valid_from,
        {{ now_utc }} as valid_to,
        false as is_active
    from {{ this }} as h
    where h.is_active
      and (
          exists (select 1 from new_rows as n where n.label = h.label)
          or not exists (select 1 from file_rows as f where f.label = h.label)
      )
)
{% endif %}

select * from new_rows
{% if is_incremental() %}
union all
select * from deactivated
{% endif %}
