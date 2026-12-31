EXECUTE DBT PROJECT FROM WORKSPACE "USER$"."PUBLIC"."DBT-Repository"
  PROJECT_ROOT='/mma_pricing_core'
  ARGS='build --target dev --vars ''{"run_date": "2027-01-03", "nightly_run_date": "2027-01-03"}''';


ALTER API INTEGRATION GITHUB_DBT_INTEGRATION
  SET ALLOWED_AUTHENTICATION_SECRETS = (DBT_DB.PUBLIC.GITHUB_PAT);

select count(*) from landing.raw_households where cur_as_of_dt = '2027-01-03' and hh_id is not null

SELECT label, COUNT(*) AS households, COUNT(DISTINCT hh_id) AS distinct_households
FROM DBT_DB.CURATED.DIM_HOUSEHOLD_LABELS
GROUP BY label;

select file_date, count(*) from presentation.mart_nightly_run_decision group by 1


2027-01-03	201382
2027-01-02	200459
2027-01-01	199722




select * from curated.fact_household_label_history where file_date = '2027-01-03' --199722








  