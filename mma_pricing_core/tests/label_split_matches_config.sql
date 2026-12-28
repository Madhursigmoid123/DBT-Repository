-- Fails if the LATEST load of dim_household_labels did not share its new households
-- between the labels that were below their target, within 1 household per label.
-- It repeats the rule in models/curated/dim_household_labels/dim_household_labels.sql:
--   target = label_percentage x all households
--   need   = target - households the label had before the load (never below 0)
-- Older loads are not checked: they followed the percentages of their own time.
-- A load made before the last LABEL_CONFIG change is not checked either, so
-- set updated_at whenever LABEL_CONFIG changes.
with latest as (
    select max(created_at) as created_at
    from {{ ref('dim_household_labels') }}
),

config as (
    select
        label_id,
        label_percentage / 100 as pct,
        max(updated_at) over () as config_changed_at
    from {{ source('raw', 'label_config') }}
),

households as (
    select
        h.label,
        count(*) as total,
        count_if(h.created_at = l.created_at) as added
    from {{ ref('dim_household_labels') }} as h
    cross join latest as l
    group by h.label
),

needs as (
    select
        c.label_id,
        coalesce(h.added, 0) as added,
        greatest(
            c.pct * (select sum(total) from households)
            - (coalesce(h.total, 0) - coalesce(h.added, 0)),
            0
        ) as need
    from config as c
    cross join latest as l
    left join households as h
        on c.label_id = h.label
    where c.config_changed_at is null or l.created_at > c.config_changed_at
),

expected as (
    select
        label_id,
        added,
        need,
        sum(added) over () * need / nullif(sum(need) over (), 0) as expected_added
    from needs
)

select *
from expected
where abs(added - expected_added) > 1
