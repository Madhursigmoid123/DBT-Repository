-- Fails if a household has a label that was never in PG_LABEL_CONFIG.
-- It reads the history (dim_label_config, active or not), not PG_LABEL_CONFIG itself:
-- a deleted label gets no new households, but the ones it has keep it.
select
    hs.household_id,
    hs.label
from {{ ref('dim_household_labels') }} as hs
where hs.label not in (
    select lc.label_id
    from {{ ref('dim_label_config') }} as lc
)
