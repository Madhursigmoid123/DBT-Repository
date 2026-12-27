-- Fails if a household has a label that is not a label_id
-- in DBT_DB.DEV.LABEL_CONFIG.
select
    hs.household_id,
    hs.label
from {{ ref('household_labels') }} as hs
where hs.label not in (
    select sc.label_id
    from {{ source('raw', 'label_config') }} as sc
)
