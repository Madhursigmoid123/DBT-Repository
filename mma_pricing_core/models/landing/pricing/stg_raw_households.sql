{{ config(materialized = 'ephemeral') }}

{#-
  RAW_HOUSEHOLDS (the new 54-column layout) under the column names the rest of the project
  uses. This is the only place that knows the names in the file.

  The names on the right must stay as they are: the approved policies
  (PG_NIGHTLY_ALLOCATION.policy_sql, compiled by the app) read them from
  fact_household_label_history.

  Not in the new files, so derived here:
    - days_since_last_rate_change: days since last_actioned_date, or since
      cur_prod_chg_dt when the account was never actioned. The policies use it
      (> 180, > 300, > 360 days): TO BE CONFIRMED by the business.
    - source_file: the daily file's name, <cur_as_of_dt>.csv.
    - loaded_at: the file's date. Re-running a day adds nothing. A corrected file
      loaded again for the same day is NOT picked up by fact_household_label_history.

  Ephemeral: nothing is created in Snowflake, the SQL is placed inside the models that use it.
-#}

select
    cur_as_of_dt                                                as file_date,
    arrangement_num                                             as account_id,
    hh_id                                                       as household_id,
    rate_pointer_eligible,
    mma_bal                                                     as balance_current,
    balance_avg_90_d                                            as balance_avg_90d,
    current_rate_bps                                            as rate_current_bps,
    datediff(
        day, coalesce(last_actioned_date, cur_prod_chg_dt), cur_as_of_dt
    )                                                           as days_since_last_rate_change,
    tenure_months,
    household_activity_status                                   as account_activity_status,
    product_breadth,
    mma_bal_hh                                                  as household_balance_total,
    cur_lob                                                     as line_of_business,
    composite_tier,
    attrition_score,
    rate_hop_propensity,
    sensitivity_cat_final                                       as elasticity_segment,
    engagement_index,
    last_actioned_date,
    to_char(cur_as_of_dt, 'YYYY-MM-DD') || '.csv'               as source_file,
    cur_as_of_dt::timestamp_ltz                                 as loaded_at
from {{ source('raw', 'raw_households') }}
