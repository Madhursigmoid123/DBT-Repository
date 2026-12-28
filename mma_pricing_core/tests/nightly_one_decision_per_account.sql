-- Fails if an account has more than one decision for the same day: matched by two
-- labels' SQL, or a rerun of the day that did not replace the earlier rows.
select file_date, account_id, count(*) as rows_for_day
from {{ ref('mart_nightly_run_decision') }}
where file_date = {{ nightly_run_date_sql() }}
group by file_date, account_id
having count(*) > 1
