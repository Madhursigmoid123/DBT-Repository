{#-
  MART_NIGHTLY_RUN: one row per day (a rerun of the same day replaces it), written last (after the
  decision rows and the decision-count test). A run counts once its row is here.
-#}
{{ config(
    materialized         = 'incremental',
    incremental_strategy = 'delete+insert',
    unique_key           = 'snapshot_date',
    tags                 = ['nightly']
) }}

{%- set evaluated = "decision <> 'UNALLOCATED'" -%}

select
    run_id,
    cast('COMPLETE' as {{ dbt.type_string() }})                                   as status,
    cast('{{ ref("fact_household_label_history") }}' as {{ dbt.type_string() }})        as source_table,
    max(file_date)                                                                as snapshot_date,
    count(*)                                                                      as accounts_in_snapshot,
    count(distinct household_id)                                                  as households_in_snapshot,
    sum(case when {{ evaluated }} then 1 else 0 end)                              as evaluated,
    count(distinct case when {{ evaluated }} then household_id end)               as evaluated_households,
    sum(case when decision = 'UNALLOCATED' then 1 else 0 end)                     as unallocated,
    count(distinct household_id)
        - count(distinct case when {{ evaluated }} then household_id end)         as unallocated_households,
    sum(case when applied_delta_bps <> 0 then 1 else 0 end)                       as actioned,
    sum(case when decision = 'UNMATCHED' then 1 else 0 end)                       as unmatched,
    sum(case when capped then 1 else 0 end)                                       as capped,
    sum(case when at_target then 1 else 0 end)                                    as at_target,
    sum(case when {{ evaluated }} then coalesce(balance_current, 0) else 0 end)   as balance_exposed,
    sum(coalesce(annual_interest_delta, 0))                                       as interest_expense_delta,
    count(*)                                                                      as decision_rows,
    max(run_at)                                                                   as run_at,
    cast('{{ var("nightly_run_by", "dbt nightly") }}' as {{ dbt.type_string() }}) as run_by
from {{ ref('mart_nightly_run_decision') }}
where run_id = '{{ invocation_id }}'
group by run_id
