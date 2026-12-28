{#-
  SCD Type 2 history of the nightly allocation (one row per label and version).

  Reads the newest allocation file loaded into NIGHTLY_ALLOCATION_FILE (the full
  export of the app's pricing.nightly_allocation, loaded by hand for now, later by
  S3 + Snowpipe) and compares it with what it already holds, by label:
    - a label whose policy_version, tree_hash or policy_sql changed: its row is
      closed (dbt_valid_to = now) and a new row opens
    - an unchanged label: nothing happens
    - a label missing from the file: its row is closed (hard_deletes='invalidate')
  The current rows are the ones with dbt_valid_to null; the view dim_nightly_allocation
  shows them as is_active = true.

  An empty file, a label listed twice or an empty policy_sql stops the run before
  anything changes (nightly_check_allocation_file), so a half-loaded file can
  never close every label.

  Never drop this table or run it with --full-refresh: it is the history.
-#}
{% snapshot nightly_allocation_snapshot %}

{{ config(
    unique_key   = 'label',
    strategy     = 'check',
    check_cols   = ['policy_version', 'tree_hash', 'policy_sql'],
    hard_deletes = 'invalidate',
    tags         = ['nightly']
) }}

{{ nightly_check_allocation_file() }}

select
    trim(label)      as label,
    policy_version,
    policy_name,
    tree_hash,
    policy_sql,
    approved_by,
    approved_at
from {{ source('nightly', 'nightly_allocation_file') }}

{% endsnapshot %}
