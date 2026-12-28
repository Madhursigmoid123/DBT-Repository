-- Fails if a label has more than one active nightly allocation row.
select label, count(*) as active_rows
from {{ ref('dim_nightly_allocation') }}
where is_active
group by label
having count(*) > 1
