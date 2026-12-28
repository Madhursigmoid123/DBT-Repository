{#-
  MART_NIGHTLY_RUN: one row per nightly run, with IS_ACTIVE, written last (after the decision
  rows and the decision-count test). A run counts once its row is here.
  Every run is kept. Running the same day again adds a row (is_active = TRUE) and switches
  that day's earlier rows to FALSE. For the current result: where is_active.
  Existing rows can only have is_active changed, and --full-refresh is ignored.
-#}
{{ config(
    materialized         = 'incremental',
    incremental_strategy = 'merge',
    unique_key           = 'run_id',
    merge_update_columns = ['is_active'],
    full_refresh         = false,
    tags                 = ['nightly']
) }}

{%- set evaluated = "decision <> 'UNALLOCATED'" -%}
{%- set cols = [
    'run_id', 'status', 'source_table', 'snapshot_date', 'accounts_in_snapshot',
    'households_in_snapshot', 'evaluated', 'evaluated_households', 'unallocated',
    'unallocated_households', 'actioned', 'unmatched', 'capped', 'at_target',
    'balance_exposed', 'interest_expense_delta', 'decision_rows', 'run_at', 'run_by'
] %}

with new_rows as (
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
        cast('{{ var("nightly_run_by", "dbt nightly") }}' as {{ dbt.type_string() }}) as run_by,
        true                                                                          as is_active
    from {{ ref('mart_nightly_run_decision') }}
    where run_id = '{{ invocation_id }}'
    group by run_id
)

{% if is_incremental() %}
, deactivated as (
    -- the day's active row from an earlier run: replaced by this run
    select
        {% for c in cols %}h.{{ c }},
        {% endfor %}false as is_active
    from {{ this }} as h
    where h.is_active
      and h.snapshot_date = {{ nightly_run_date_sql() }}
      and h.run_id <> '{{ invocation_id }}'
      and exists (select 1 from new_rows)
)
{% endif %}

select * from new_rows
{% if is_incremental() %}
union all
select * from deactivated
{% endif %}
