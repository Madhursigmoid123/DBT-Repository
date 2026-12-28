{#-
  MART_NIGHTLY_RUN_DIVISION: one row per label per nightly run (labels with an allocation),
  totalled from this run's MART_NIGHTLY_RUN_DECISION rows, with IS_ACTIVE.
  Every run is kept. Running the same day again adds the new run's rows (is_active = TRUE)
  and switches that day's earlier rows to FALSE. For the current result: where is_active.
  Existing rows can only have is_active changed, and --full-refresh is ignored.
-#}
{{ config(
    materialized         = 'incremental',
    incremental_strategy = 'merge',
    unique_key           = ['run_id', 'label'],
    merge_update_columns = ['is_active'],
    full_refresh         = false,
    tags                 = ['nightly']
) }}

{%- set cols = [
    'run_id', 'label', 'snapshot_date', 'policy_version', 'policy_name', 'tree_hash',
    'households', 'evaluated', 'actioned', 'unmatched', 'capped', 'at_target',
    'avg_delta_bps', 'balance_exposed', 'balance_actioned', 'interest_expense_delta',
    'run_at', 'by_action'
] %}

with d as (
    select *
    from {{ ref('mart_nightly_run_decision') }}
    where run_id = '{{ invocation_id }}'
      and decision <> 'UNALLOCATED'
),

totals as (
    select
        run_id,
        label,
        max(file_date)                                                       as snapshot_date,
        max(policy_version)                                                  as policy_version,
        max(policy_name)                                                     as policy_name,
        max(tree_hash)                                                       as tree_hash,
        count(distinct household_id)                                         as households,
        count(*)                                                             as evaluated,
        sum(case when applied_delta_bps <> 0 then 1 else 0 end)              as actioned,
        sum(case when decision = 'UNMATCHED' then 1 else 0 end)              as unmatched,
        sum(case when capped then 1 else 0 end)                              as capped,
        sum(case when at_target then 1 else 0 end)                           as at_target,
        round(
            cast(sum(applied_delta_bps) as {{ dbt.type_numeric() }})
            / nullif(sum(case when applied_delta_bps <> 0 then 1 else 0 end), 0),
            1)                                                               as avg_delta_bps,
        sum(coalesce(balance_current, 0))                                    as balance_exposed,
        sum(case when applied_delta_bps <> 0
                 then coalesce(balance_current, 0) else 0 end)               as balance_actioned,
        sum(coalesce(annual_interest_delta, 0))                              as interest_expense_delta,
        max(run_at)                                                          as run_at
    from d
    group by run_id, label
),

actions as (
    select label, action_key, count(*) as n
    from d
    group by label, action_key
),

by_action as (
    select label, {{ nightly_obj_agg('action_key', 'n') }} as by_action
    from actions
    group by label
),

new_rows as (
    select t.*, b.by_action, true as is_active
    from totals as t
    left join by_action as b
        on b.label = t.label
)

{% if is_incremental() %}
, deactivated as (
    -- the day's active rows from earlier runs: replaced by this run, also for a label
    -- that this run no longer has
    select
        {% for c in cols %}h.{{ c }},
        {% endfor %}false as is_active
    from {{ this }} as h
    where h.is_active
      and h.snapshot_date = {{ nightly_run_date_sql() }}
      and h.run_id <> '{{ invocation_id }}'
      and exists (
          select 1 from {{ ref('mart_nightly_run_decision') }}
          where run_id = '{{ invocation_id }}'
      )
)
{% endif %}

select * from new_rows
{% if is_incremental() %}
union all
select * from deactivated
{% endif %}
