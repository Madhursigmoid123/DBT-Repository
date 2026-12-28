{#-
  SCD Type 2 history of LABEL_CONFIG: which percentages applied when.

  When a label's percentage or priority changes, its row is closed
  (dbt_valid_to = now) and a new row opens. A deleted label's row is closed.
  The rows with dbt_valid_to null are the percentages in force now.

  It records changes only when it runs, so run it with dim_household_labels:
    dbt build --select label_config_snapshot dim_household_labels
  Never drop this table: it is the history.
-#}
{% snapshot label_config_snapshot %}

{{ config(
    unique_key   = 'label_id',
    strategy     = 'check',
    check_cols   = ['label_percentage', 'priority'],
    hard_deletes = 'invalidate',
    tags         = ['segmentation']
) }}

select
    label_id,
    lable_name,
    label_percentage,
    priority,
    updated_at
from {{ source('raw', 'label_config') }}

{% endsnapshot %}
