-- Fails if any account has more than one active row for the same file_date.
select
    file_date,
    account_id,
    count(*) as active_rows
from {{ ref('fact_household_label_history') }}
where is_active
group by file_date, account_id
having count(*) > 1
