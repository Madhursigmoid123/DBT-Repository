-- Fails if accounts of the same household got different labels
-- in the same load.
select
    file_date,
    loaded_at,
    household_id,
    count(distinct label) as labels
from {{ ref('fact_household_label_history') }}
where household_id is not null
group by file_date, loaded_at, household_id
having count(distinct label) > 1
