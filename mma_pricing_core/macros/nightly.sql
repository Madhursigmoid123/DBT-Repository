{#-
  Macros for the nightly run (models/nightly). The policy logic is not written
  here: each label's SQL comes from the app (pricing.nightly_allocation.policy_sql,
  compiled from the approved policy tree exactly as the console runs it), through
  the allocation file and the nightly_allocation_snapshot.
-#}


{#- The date the nightly run is for: var nightly_run_date (YYYY-MM-DD), else yesterday (IST),
     the same day dim_household_labels uses. -#}
{% macro nightly_run_date_sql() -%}
    {%- set d = var('nightly_run_date', none) -%}
    {%- if d -%}
        cast('{{ d }}' as date)
    {%- else -%}
        dateadd(day, -1, convert_timezone('Asia/Kolkata', current_timestamp())::date)
    {%- endif -%}
{%- endmacro %}


{#- The checks below run only when this model or snapshot is really being built
    (dbt run / build / snapshot with it selected), never on compile, parse or a
    project deploy, which compile every model before any table exists. -#}
{% macro nightly_checks_apply() -%}
    {{- return(execute
               and flags.WHICH in ['run', 'build', 'snapshot']
               and model.unique_id in selected_resources) -}}
{%- endmacro %}


{#- Stop the snapshot before it changes anything if the loaded file is unusable. -#}
{% macro nightly_check_allocation_file() %}
    {%- if nightly_checks_apply() -%}
        {%- set q -%}
            select
                count(*),
                count(distinct trim(label)),
                sum(case when policy_sql is null or trim(policy_sql) = '' then 1 else 0 end),
                sum(case when label is null or trim(label) = '' then 1 else 0 end)
            from {{ source('nightly', 'nightly_allocation_file') }}
        {%- endset -%}
        {%- set r = run_query(q).rows[0] -%}
        {%- if r[0] == 0 -%}
            {{ exceptions.raise_compiler_error(
                "The nightly allocation file table is empty. Load the full allocation file"
                ~ " (every label), then run again. Nothing was changed.") }}
        {%- endif -%}
        {%- if r[1] != r[0] -%}
            {{ exceptions.raise_compiler_error(
                "The nightly allocation file lists a label more than once (" ~ r[0] ~ " rows, "
                ~ r[1] ~ " labels). Clear the table and load one file only. Nothing was changed.") }}
        {%- endif -%}
        {%- if (r[2] or 0) > 0 or (r[3] or 0) > 0 -%}
            {{ exceptions.raise_compiler_error(
                "The nightly allocation file has rows without a label or without policy_sql."
                ~ " Export again from the app (every approved label has its SQL). Nothing was changed.") }}
        {%- endif -%}
    {%- endif -%}
{% endmacro %}


{#- Stop the nightly run before it writes anything if there is nothing to run. -#}
{% macro nightly_check_run(src, alloc, run_date) %}
    {%- if nightly_checks_apply() -%}
        {%- set n = run_query(
            "select count(*) from " ~ src ~ " where file_date = " ~ run_date ~ " and is_active"
        ).rows[0][0] -%}
        {%- if n == 0 -%}
            {%- set d = run_query("select " ~ run_date).rows[0][0] -%}
            {{ exceptions.raise_compiler_error(
                "No active rows in " ~ src ~ " for " ~ d ~ ": the day's data has not been"
                ~ " loaded (or labelled) yet. Load it, then run again (for another day:"
                ~ " --vars '{nightly_run_date: YYYY-MM-DD}'). Nothing was written.") }}
        {%- endif -%}
        {%- set a = run_query("select count(*) from " ~ alloc ~ " where is_active").rows[0][0] -%}
        {%- if a == 0 -%}
            {{ exceptions.raise_compiler_error(
                "No active nightly allocation: load the allocation file and run the snapshot"
                ~ " (dbt snapshot -s nightly_allocation_snapshot) first. Nothing was written.") }}
        {%- endif -%}
    {%- endif -%}
{% endmacro %}


{#- What the policies decided, one row per evaluated account: every active label's
    policy_sql with {source}, {run_date} and {run_id} filled in, joined with UNION ALL.
    Accounts of labels with no active allocation (or no label) are not here: the
    decision model marks them UNALLOCATED. -#}
{% macro nightly_decided_rows(src, alloc, run_date) %}
    {%- set cols = [
        'account_id', 'policy_version', 'policy_name', 'tree_hash', 'action_key',
        'action_kind', 'node_path', 'decision', 'requested_delta_bps',
        'applied_delta_bps', 'rate_after_bps', 'capped', 'at_target',
        'annual_interest_delta'] -%}
    {%- set parts = [] -%}
    {%- if nightly_checks_apply() -%}
        {%- set rows = run_query(
            "select label, policy_sql from " ~ alloc ~ " where is_active order by label"
        ).rows -%}
        {%- for r in rows -%}
            {%- set sql = r[1]
                | replace('{source}', src | string)
                | replace('{run_date}', '(' ~ run_date ~ ')')
                | replace('{run_id}', "'" ~ invocation_id ~ "'") -%}
            {%- do parts.append(
                "select " ~ cols | join(', ') ~ " from (\n" ~ sql ~ "\n) as label_" ~ loop.index
                ~ " /* " ~ r[0] ~ " */") -%}
        {%- endfor -%}
    {%- endif -%}
    {%- if parts -%}
        {{ parts | join('\nunion all\n') }}
    {%- else -%}
        {#- compile, parse or deploy (or nothing allocated): an empty set with the right columns -#}
        select
            cast(null as {{ dbt.type_string() }}) as account_id,
            cast(null as {{ dbt.type_int() }}) as policy_version,
            cast(null as {{ dbt.type_string() }}) as policy_name,
            cast(null as {{ dbt.type_string() }}) as tree_hash,
            cast(null as {{ dbt.type_string() }}) as action_key,
            cast(null as {{ dbt.type_string() }}) as action_kind,
            cast(null as {{ dbt.type_string() }}) as node_path,
            cast(null as {{ dbt.type_string() }}) as decision,
            cast(null as {{ dbt.type_bigint() }}) as requested_delta_bps,
            cast(null as {{ dbt.type_bigint() }}) as applied_delta_bps,
            cast(null as {{ dbt.type_bigint() }}) as rate_after_bps,
            cast(null as {{ dbt.type_boolean() }}) as capped,
            cast(null as {{ dbt.type_boolean() }}) as at_target,
            cast(null as {{ dbt.type_numeric() }}) as annual_interest_delta
        where 1 = 0
    {%- endif -%}
{% endmacro %}


{#- An object of key -> value per group (the division's BY_ACTION counts). -#}
{% macro nightly_obj_agg(key, value) -%}
    {{ return(adapter.dispatch('nightly_obj_agg')(key, value)) }}
{%- endmacro %}

{% macro snowflake__nightly_obj_agg(key, value) -%}
    object_agg({{ key }}, to_variant({{ value }}))
{%- endmacro %}

{% macro default__nightly_obj_agg(key, value) -%}
    jsonb_object_agg({{ key }}, {{ value }})
{%- endmacro %}
