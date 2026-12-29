-- Fails if the LATEST load of dim_household_labels did not split its new households
-- by the PG_LABEL_CONFIG percentages, to within 1 household per label (rounding).
-- It repeats the rule in models/curated/dim_household_labels/dim_household_labels.sql:
--   share = label_percentage x new households
-- The whole table is not checked: after a percentage change, earlier households keep
-- their labels, so the overall split differs from PG_LABEL_CONFIG.
-- Older loads are not checked: they followed the percentages of their own time.
-- A load made before the latest PG_LABEL_CONFIG upload is not checked either: it followed
-- the percentages uploaded before that.
with latest as (
    select max(created_at) as created_at
    from {{ ref('dim_household_labels') }}
),

config as (
    select
        label_id,
        label_percentage / 100 as pct,
        max(loaded_at) over () as config_changed_at
    from {{ latest_load(source('raw', 'pg_label_config')) }}
),

new_households as (
    select
        h.label,
        count(*) as added
    from {{ ref('dim_household_labels') }} as h
    inner join latest as l
        on h.created_at = l.created_at
    group by h.label
),

expected as (
    select
        c.label_id,
        coalesce(h.added, 0) as added,
        c.pct * (select sum(added) from new_households) as expected_added
    from config as c
    cross join latest as l
    left join new_households as h
        on c.label_id = h.label
    where c.config_changed_at is null or l.created_at > c.config_changed_at
)

select *
from expected
where abs(added - expected_added) >= 1
