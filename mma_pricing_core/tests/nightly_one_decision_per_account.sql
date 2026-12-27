-- Fails if an account appears twice in this nightly run (e.g. one account
-- matched by two labels' SQL).
select account_id, count(*) as rows_in_run
from {{ ref('nightly_run_decision') }}
where run_id = '{{ invocation_id }}'
group by account_id
having count(*) > 1
