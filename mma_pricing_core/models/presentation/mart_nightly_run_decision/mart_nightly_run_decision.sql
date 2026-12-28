{#-
  MART_NIGHTLY_RUN_DECISION: one row per account per nightly run, with IS_ACTIVE.
  Every run is kept. Running the same day again adds the new run's rows (is_active = TRUE)
  and switches ALL of that day's earlier rows to FALSE, so the day has one active result.
  For the current result, always read: where is_active.

  For the run date (yesterday, or var nightly_run_date) every active account of
  fact_household_label_history gets one row: RUN_ID, the whole input row, then what its
  label's approved policy decided. Labels with no active allocation (and accounts
  with no label) get DECISION = 'UNALLOCATED' and keep their rate.

  The decisions come from each label's policy_sql (dim_nightly_allocation, is_active),
  compiled by the app from the approved tree, so they match the console exactly.
  RUN_ID is dbt's invocation_id: one run per dbt build.

  - IS_ACTIVE here is about the RUN. It replaces the history table's is_active, which is
    always TRUE for the rows read here.
  - merge_update_columns: existing rows can only have is_active changed, so an earlier
    run's decisions are never overwritten.
  - full_refresh = false: --full-refresh is ignored for this model, protecting history.

  Stops before writing when the day has no data or nothing is allocated
  (nightly_check_run). A run counts once its MART_NIGHTLY_RUN row exists.
-#}

{{ config(
    materialized         = 'incremental',
    incremental_strategy = 'merge',
    unique_key           = ['run_id', 'account_id'],
    merge_update_columns = ['is_active'],
    full_refresh         = false,
    tags                 = ['nightly']
) }}

{#- the input row: every column of fact_household_label_history except is_active -#}
{%- set input_cols = [
    'file_date', 'household_id', 'account_id', 'label',
    'rate_pointer_eligible', 'balance_current', 'balance_avg_90d', 'rate_current_bps',
    'days_since_last_rate_change', 'tenure_months', 'account_activity_status',
    'product_breadth', 'household_balance_total', 'line_of_business', 'composite_tier',
    'attrition_score', 'rate_hop_propensity', 'elasticity_segment', 'engagement_index',
    'last_actioned_date', 'source_file', 'loaded_at'
] -%}
{%- set decision_cols = [
    'policy_version', 'policy_name', 'tree_hash', 'action_key', 'action_kind', 'node_path',
    'decision', 'requested_delta_bps', 'applied_delta_bps', 'rate_after_bps', 'capped',
    'at_target', 'annual_interest_delta'
] -%}

{%- set src = ref('fact_household_label_history') -%}
{%- set alloc = ref('dim_nightly_allocation') -%}
{%- set run_date = nightly_run_date_sql() -%}

{{ nightly_check_run(src, alloc, run_date) }}

with day_rows as (
    select *
    from {{ src }}
    where file_date = {{ run_date }}
      and is_active
),

decided as (
{{ nightly_decided_rows(src, alloc, run_date) }}
),

new_rows as (
    select
        cast('{{ invocation_id }}' as {{ dbt.type_string() }})   as run_id,
        {% for c in input_cols %}s.{{ c }},
        {% endfor %}d.policy_version,
        d.policy_name,
        d.tree_hash,
        d.action_key,
        d.action_kind,
        d.node_path,
        coalesce(d.decision, 'UNALLOCATED')                       as decision,
        d.requested_delta_bps,
        d.applied_delta_bps,
        coalesce(d.rate_after_bps, s.rate_current_bps)            as rate_after_bps,
        d.capped,
        d.at_target,
        d.annual_interest_delta,
        {{ dbt.current_timestamp() }}                             as run_at,
        true                                                      as is_active
    from day_rows as s
    left join decided as d
        on d.account_id = s.account_id
)

{% if is_incremental() %}
, deactivated as (
    -- the day's active rows from earlier runs: replaced by this run
    select
        h.run_id,
        {% for c in input_cols + decision_cols %}h.{{ c }},
        {% endfor %}h.run_at,
        false as is_active
    from {{ this }} as h
    where h.is_active
      and h.file_date = {{ run_date }}
      and h.run_id <> '{{ invocation_id }}'
      and exists (select 1 from new_rows)
    -- one row per key, so a failed run that left duplicates cannot block the merge
    qualify row_number() over (partition by h.run_id, h.account_id order by h.run_at) = 1
)
{% endif %}

select * from new_rows
{% if is_incremental() %}
union all
select * from deactivated
{% endif %}
