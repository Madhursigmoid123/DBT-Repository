-- One-time step for the nightly marts history (branch nightly-marts-history).
-- Run it once in each environment, right before the new code is deployed there: DEV, QA, PROD.
-- The old code cannot write to these two tables once the column exists, so do both together.
-- MART_NIGHTLY_RUN_DECISION needs no new column: it already has IS_ACTIVE, all TRUE.
-- If the tables do not exist yet in an environment, skip this: the first run creates them.
-- Set the environment on the next line.
use schema dbt_db.dev;

alter table mart_nightly_run add column if not exists is_active boolean;
alter table mart_nightly_run_division add column if not exists is_active boolean;

-- before this change every day had one result, so every existing row is active
update mart_nightly_run set is_active = true where is_active is null;
update mart_nightly_run_division set is_active = true where is_active is null;

-- check: total and active must be equal in every row
select 'mart_nightly_run' as table_name, count(*) as total, count_if(is_active) as active from mart_nightly_run
union all
select 'mart_nightly_run_division', count(*), count_if(is_active) from mart_nightly_run_division
union all
select 'mart_nightly_run_decision', count(*), count_if(is_active) from mart_nightly_run_decision;
