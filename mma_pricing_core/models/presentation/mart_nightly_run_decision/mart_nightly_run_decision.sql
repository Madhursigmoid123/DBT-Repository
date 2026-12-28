{#-
  MART_NIGHTLY_RUN_DECISION: one row per account per day. Running the same day again
  replaces that day's rows (delete+insert on file_date), so each day has one result.

  For the run date (yesterday, or var nightly_run_date) every active account of
  fact_household_label_history gets one row: RUN_ID, the whole input row, then what its
  label's approved policy decided. Labels with no active allocation (and accounts
  with no label) get DECISION = 'UNALLOCATED' and keep their rate.

  The decisions come from each label's policy_sql (dim_nightly_allocation, is_active),
  compiled by the app from the approved tree, so they match the console exactly.
  RUN_ID is dbt's invocation_id: one run per dbt build.

  Stops before writing when the day has no data or nothing is allocated
  (nightly_check_run). A run counts once its MART_NIGHTLY_RUN row exists.
-#}

{{ config(
    materialized         = 'incremental',
    incremental_strategy = 'delete+insert',
    unique_key           = 'file_date',
    on_schema_change     = 'append_new_columns',
    tags                 = ['nightly']
) }}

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
)

select
    cast('{{ invocation_id }}' as {{ dbt.type_string() }})   as run_id,
    s.*,
    d.policy_version,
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
    {{ dbt.current_timestamp() }}                             as run_at
from day_rows as s
left join decided as d
    on d.account_id = s.account_id
