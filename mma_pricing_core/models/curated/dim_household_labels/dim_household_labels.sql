{{ config(
    materialized         = 'incremental',
    incremental_strategy = 'append',
    tags                 = ['segmentation']
) }}

{#-
  Household-level segmentation. ONE model, two behaviours:
  - --full-refresh (or very first run): AD-HOC. Drops the table and randomly
    splits that day's HOUSEHOLDS across the labels in
    LABEL_CONFIG (source raw.label_config), using their label_percentage values.
  - normal run: NIGHTLY. Appends ONLY households not already in this table.
    Tonight's new households go to the labels that are below their target,
    so the WHOLE table moves to the LABEL_CONFIG percentages.
    Existing households are never touched.
  Both behaviours use the same steps:
    target = label_percentage x (existing + new households)
    need   = target - households the label already has (never below 0)
    New households are shared in proportion to need. Whole households only:
    the leftovers go to the largest remainders, ties to the lowest
    LABEL_CONFIG.priority. Counts always add up to N.
  On a full refresh nothing exists yet, so need = the plain percentage split.
  While a label is above its target it gets no new households.
  Which household gets which label is random.
  Every account in a household inherits the household's label
  (see fact_household_label_history).
  Accounts with a blank household_id (null or '') are skipped. When a later
  file gives them a household, that household is picked up here (if new) and
  the accounts inherit its label.
  LABEL_CONFIG itself is checked by tests/label_config_is_valid.sql.
-#}

{% set run_date = var('run_date') %}
{% if run_date %}
    {% set file_date_sql = "'" ~ run_date ~ "'::date" %}
{% else %}
    {#- no run_date: yesterday (IST), the day the latest file is for -#}
    {% set file_date_sql = "dateadd(day, -1, convert_timezone('Asia/Kolkata', current_timestamp())::date)" %}
{% endif %}

{% set load_type = 'NIGHTLY_DELTA' if is_incremental() else 'ADHOC' %}

with day_input as (
    select distinct trim(household_id) as household_id
    from {{ source('raw', 'raw_households') }}
    where
        file_date = {{ file_date_sql }}
        -- blank household: not labeled
        and nullif(trim(household_id), '') is not null
),

{% if is_incremental() %}

    -- NIGHTLY: only households that do not exist yet
    households_to_split as (
        select d.household_id
        from day_input as d
        where not exists (
            select 1
            from {{ this }} as t
            where t.household_id = d.household_id
        )
    ),

{% else %}

    -- AD-HOC: all of the day's households
    households_to_split as (
        select household_id
        from day_input
    ),

{% endif %}

    -- households in random order, ranked 1..N
    shuffled as (
        select
            household_id,
            row_number() over (order by random()) as rand_rank
        from households_to_split
    ),

    -- households each label already has
    existing as (
        {% if is_incremental() %}
            select
                label,
                count(*) as households
            from {{ this }}
            group by label
        {% else %}
            select
                cast(null as varchar) as label,
                0 as households
            where false
        {% endif %}
    ),

    totals as (
        select
            (select count(*) from households_to_split) as new_households,
            (select coalesce(sum(households), 0) from existing) as existing_households
    ),

    -- how far each label is below its target
    needs as (
        select
            c.label_id,
            c.priority,
            t.new_households,
            greatest(
                c.label_percentage / 100 * (t.existing_households + t.new_households)
                - coalesce(e.households, 0),
                0
            ) as need
        from {{ source('raw', 'label_config') }} as c
        cross join totals as t
        left join existing as e
            on c.label_id = e.label
    ),

    -- each label's share of the new households, before rounding
    quotas as (
        select
            label_id,
            priority,
            new_households,
            round(new_households * need / nullif(sum(need) over (), 0), 6) as quota
        from needs
    ),

    -- whole households: round down, then leftovers to the largest remainders
    counts as (
        select
            label_id,
            priority,
            floor(quota)
            + case
                when
                    row_number() over (
                        order by quota - floor(quota) desc, priority, label_id
                    ) <= new_households - sum(floor(quota)) over ()
                    then 1
                else 0
            end as households
        from quotas
    ),

    -- each label owns a band of ranks, e.g. 4 and 1: ranks 1-4 and rank 5
    bands as (
        select
            label_id,
            sum(households) over (order by priority, label_id) - households as rank_from,
            sum(households) over (order by priority, label_id) as rank_to
        from counts
    )

select  -- noqa: ST06
    s.household_id,
    b.label_id as label,
    current_timestamp() as created_at,
    '{{ load_type }}' as created_by,
    current_timestamp() as updated_at,
    '{{ load_type }}' as updated_by
from shuffled as s
inner join bands as b
    on
        s.rand_rank > b.rank_from
        and s.rand_rank <= b.rank_to
