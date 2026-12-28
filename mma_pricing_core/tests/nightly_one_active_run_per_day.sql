-- Fails if the run date does not have exactly one active run, the same one in
-- MART_NIGHTLY_RUN, MART_NIGHTLY_RUN_DIVISION and MART_NIGHTLY_RUN_DECISION.
-- (The division may have no rows, when no label of the day has an allocation.)
with active_runs as (
    select 'mart_nightly_run' as table_name, run_id
    from {{ ref('mart_nightly_run') }}
    where is_active and snapshot_date = {{ nightly_run_date_sql() }}

    union

    select 'mart_nightly_run_division' as table_name, run_id
    from {{ ref('mart_nightly_run_division') }}
    where is_active and snapshot_date = {{ nightly_run_date_sql() }}

    union

    select 'mart_nightly_run_decision' as table_name, run_id
    from {{ ref('mart_nightly_run_decision') }}
    where is_active and file_date = {{ nightly_run_date_sql() }}
)

select
    count(distinct run_id) as active_runs,
    count(distinct case when table_name <> 'mart_nightly_run_division' then table_name end)
        as tables_with_a_run
from active_runs
having count(distinct run_id) <> 1
    or count(distinct case when table_name <> 'mart_nightly_run_division' then table_name end) <> 2
