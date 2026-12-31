{{ config(
    materialized          = 'incremental',
    incremental_strategy  = 'merge',
    unique_key            = ['file_date', 'account_id', 'loaded_at'],
    merge_update_columns  = ['is_active'],
    full_refresh          = false,
    tags                  = ['segmentation']
) }}

{#-
  Every raw_households row + its HOUSEHOLD's label AT LOAD TIME + is_active.
  - All accounts in a household carry the same label (joined on hh_id).
  - Accounts with a blank household_id (null or '') do NOT flow into this table.
    When a later file gives them a household, they flow in with that household's label.
  - Takes ONE day: raw rows whose file_date is var run_date, or yesterday (IST)
    when no run_date is passed -- the same day dim_household_labels labels.
    Of that day, only rows newer than what this table has for that day (by loaded_at),
    so a re-run adds nothing. The new files have no load time: loaded_at is the file's
    date (see stg_raw_households), so a reload of the same day is not picked up.
  - is_active = TRUE for the latest load of each (file_date, account_id);
    older loads of the same date + account are switched to FALSE.
  - merge_update_columns: existing rows can only have is_active changed,
    so historical labels are never overwritten.
  - full_refresh = false: --full-refresh is ignored for this model, protecting history.
-#}

{%- set fields = [
    'rate_pointer_eligible', 'balance_current', 'balance_avg_90d', 'rate_current_bps',
    'days_since_last_rate_change', 'tenure_months', 'account_activity_status',
    'product_breadth', 'household_balance_total', 'line_of_business', 'composite_tier',
    'attrition_score', 'rate_hop_propensity', 'elasticity_segment', 'engagement_index',
    'last_actioned_date', 'source_file'
] -%}

{% set run_date = var('run_date') %}
{% if run_date %}
    {% set file_date_sql = "'" ~ run_date ~ "'::date" %}
{% else %}
    {#- no run_date: yesterday (IST), as in dim_household_labels -#}
    {% set file_date_sql = "dateadd(day, -1, convert_timezone('Asia/Kolkata', current_timestamp())::date)" %}
{% endif %}

with new_raw as (
    select r.*
    from {{ ref('stg_raw_households') }} r
    where r.file_date = {{ file_date_sql }}                -- one day only
      and nullif(trim(r.household_id), '') is not null   -- blank household: wait for a later file
    {% if is_incremental() %}
      and r.loaded_at > (
        select coalesce(max(loaded_at), '1900-01-01'::timestamp_ltz) from {{ this }}
        where file_date = {{ file_date_sql }}
      )
    {% endif %}
),

new_rows as (
    select
        n.file_date,
        trim(n.household_id) as household_id,
        n.account_id,
        s.label,
        {% for f in fields %}n.{{ f }},
        {% endfor %}n.loaded_at,
        row_number() over (
            partition by n.file_date, n.account_id
            order by n.loaded_at desc
        ) = 1 as is_active
    from new_raw n
    left join {{ ref('dim_household_labels') }} s
           on s.hh_id = trim(n.household_id)
)

{% if is_incremental() %}
, deactivated as (
    -- currently-active rows that now have a newer load for the same date + account
    select
        h.file_date,
        h.household_id,
        h.account_id,
        h.label,
        {% for f in fields %}h.{{ f }},
        {% endfor %}h.loaded_at,
        false as is_active
    from {{ this }} h
    where h.is_active
      and exists (
          select 1 from new_rows n
          where n.file_date  = h.file_date
            and n.account_id = h.account_id
      )
)
{% endif %}

select * from new_rows
{% if is_incremental() %}
union all
select * from deactivated
{% endif %}
