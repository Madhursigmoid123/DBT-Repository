{#-
  MART_NIGHTLY_RUN_DIVISION: one row per label per day (labels with an allocation),
  totalled from this run's MART_NIGHTLY_RUN_DECISION rows. A rerun of the same day first
  deletes that day's rows (pre_hook), then writes the new ones, so each day has one result.
-#}
{{ config(
    materialized         = 'incremental',
    incremental_strategy = 'append',
    pre_hook             = "{% if is_incremental() %}delete from {{ this }} where snapshot_date = {{ nightly_run_date_sql() }}{% endif %}",
    tags                 = ['nightly']
) }}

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
)

select t.*, b.by_action
from totals as t
left join by_action as b
    on b.label = t.label
