execute dbt project dbt_db.dev.mma_pricing_core
args='build --target dev --select source:raw.pg_label_config dim_label_config dim_household_labels fact_household_label_history --indirect-selection cautious --vars "{run_date: 2026-12-27}"';

