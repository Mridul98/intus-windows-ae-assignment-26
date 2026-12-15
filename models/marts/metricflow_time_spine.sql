{{ config(materialized='table') }}
-- Daily calendar required by MetricFlow (cross-database via dbt.date_spine).
select cast(date_day as date) as date_day
from (
    {{ dbt.date_spine(
        datepart="day",
        start_date="cast('2020-01-01' as date)",
        end_date="cast('2030-12-31' as date)"
    ) }}
) as spine
