-- Fails if LABEL_CONFIG (source raw.label_config) is not a valid label setup:
--   - it has no labels
--   - label_percentage values do not add up to 100
--   - a priority (the tie rule) is missing or used twice
-- In `dbt build` this runs before dim_household_labels, so a bad config
-- skips the model instead of building wrong labels.
select
    count(*) as labels,
    sum(label_percentage) as total_percentage
from {{ source('raw', 'label_config') }}
having
    count(*) = 0
    or sum(label_percentage) != 100
    or count(distinct priority) != count(*)
