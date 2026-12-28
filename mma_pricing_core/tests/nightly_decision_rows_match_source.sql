-- Fails if this nightly run did not write exactly one decision row per active
-- account of the run date (so MART_NIGHTLY_RUN_DIVISION and MART_NIGHTLY_RUN are not written).
{# fact_household_label_history is named here without ref() on purpose: with a ref,
    `dbt build --select fact_household_label_history` (the labelling task) would also
    run this nightly test, before any nightly table exists. #}
{% set decisions = ref('mart_nightly_run_decision') -%}
{% set history = api.Relation.create(
        database=decisions.database, schema=decisions.schema,
        identifier='fact_household_label_history') %}

with run_rows as (
    select count(*) as n, max(file_date) as day
    from {{ decisions }}
    where run_id = '{{ invocation_id }}'
),

source_rows as (
    select count(*) as n
    from {{ history }}
    where file_date = {{ nightly_run_date_sql() }}
      and is_active
)

select r.n as decision_rows, s.n as active_rows
from run_rows as r
cross join source_rows as s
where r.n <> s.n
