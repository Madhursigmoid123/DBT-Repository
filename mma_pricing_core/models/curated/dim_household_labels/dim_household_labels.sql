{{ config(
    materialized         = 'incremental',
    incremental_strategy = 'append',
    full_refresh         = false,
    tags                 = ['segmentation']
) }}

{#-
  Household-level segmentation, run nightly.
  - Appends ONLY households not already in this table. Existing households are
    never touched, so a household keeps its label.
  - Each run's new households are split by the label_percentage values in PG_LABEL_CONFIG
    (source raw.pg_label_config, its latest upload), whatever number of households each label already has.
  - The percentages can be changed at any time and apply from the next run. Only
    households that arrive after the change follow them, so the overall split moves
    towards the new percentages gradually.
  - full_refresh = false: --full-refresh is ignored for this model, so labels
    cannot be reshuffled by accident.
  - When the table is new or empty, every household of the day is new, so all of
    them are split.
  Steps:
    share = label_percentage x new households
    Whole households only: every share is rounded down, then the households left over
    go one each to the largest decimals. Between equal decimals the pick is random,
    fresh on every run, so no label is always first and it evens out over time.
    Counts always add up to the number of new households.
  Which household gets which label is random.
  Every account in a household inherits the household's label
  (see fact_household_label_history).
  Accounts with a blank household_id (null or '') are skipped. When a later
  file gives them a household, that household is picked up here (if new) and
  the accounts inherit its label.
  PG_LABEL_CONFIG itself is checked by tests/label_config_is_valid.sql.
-#}

{% set run_date = var('run_date') %}
{% if run_date %}
    {% set file_date_sql = "'" ~ run_date ~ "'::date" %}
{% else %}
    {#- no run_date: yesterday (IST), the day the latest file is for -#}
    {% set file_date_sql = "dateadd(day, -1, convert_timezone('Asia/Kolkata', current_timestamp())::date)" %}
{% endif %}

with day_input as (
    select distinct trim(household_id) as household_id
    from {{ source('raw', 'raw_households') }}
    where
        file_date = {{ file_date_sql }}
        -- blank household: not labeled
        and nullif(trim(household_id), '') is not null
),

    -- only households that do not have a label yet
    households_to_split as (
        select d.household_id
        from day_input as d
        {% if is_incremental() %}
        where not exists (
            select 1
            from {{ this }} as t
            where t.household_id = d.household_id
        )
        {% endif %}
    ),

    -- households in random order, ranked 1..N
    shuffled as (
        select
            household_id,
            row_number() over (order by random()) as rand_rank
        from households_to_split
    ),

    totals as (
        select count(*) as new_households
        from households_to_split
    ),

    -- each label's share of the new households, before rounding
    quotas as (
        select
            c.label_id,
            t.new_households,
            round(
                t.new_households * c.label_percentage
                / nullif(sum(c.label_percentage) over (), 0),
                6
            ) as quota
        from {{ latest_load(source('raw', 'pg_label_config')) }} as c
        cross join totals as t
    ),

    -- who is first in line for a leftover household: the largest decimals,
    -- and a random pick between equal ones
    ranked as (
        select
            label_id,
            new_households,
            quota,
            row_number() over (
                order by quota - floor(quota) desc, random()
            ) as leftover_rank
        from quotas
    ),

    -- whole households: round down, then one leftover each to the first in line
    counts as (
        select
            label_id,
            leftover_rank,
            floor(quota)
            + case
                when leftover_rank <= new_households - sum(floor(quota)) over ()
                    then 1
                else 0
            end as households
        from ranked
    ),

    -- each label owns a band of ranks, e.g. 4 and 1: ranks 1-4 and rank 5.
    -- The households are in random order, so the order of the bands does not matter.
    bands as (
        select
            label_id,
            households,
            sum(households) over (order by leftover_rank) as rank_to
        from counts
    )

select  -- noqa: ST06
    s.household_id,
    b.label_id as label,
    current_timestamp() as created_at,
    'NIGHTLY_DELTA' as created_by,
    current_timestamp() as updated_at,
    'NIGHTLY_DELTA' as updated_by
from shuffled as s
inner join bands as b
    on
        s.rand_rank > b.rank_to - b.households
        and s.rand_rank <= b.rank_to
