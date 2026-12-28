-- Fails if a household has a label that is not a label_id
-- in LABEL_CONFIG (source raw.label_config).
select
    hs.household_id,
    hs.label
from {{ ref('dim_household_labels') }} as hs
where hs.label not in (
    select sc.label_id
    from {{ source('raw', 'label_config') }} as sc
)
