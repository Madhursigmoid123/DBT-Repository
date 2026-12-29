execute dbt project dbt_db.dev.mma_pricing_core
args='build --target dev --select nightly_allocation_snapshot+ --vars "{nightly_run_date: 2026-12-27}"';


select * from nightly_allocation_file