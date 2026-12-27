{#- The nightly allocation's history, with is_active = the row in force now. -#}
{{ config(materialized='view', tags=['nightly']) }}

select
    label,
    policy_version,
    policy_name,
    tree_hash,
    policy_sql,
    approved_by,
    approved_at,
    dbt_valid_from          as valid_from,
    dbt_valid_to            as valid_to,
    dbt_valid_to is null    as is_active
from {{ ref('nightly_allocation_snapshot') }}
