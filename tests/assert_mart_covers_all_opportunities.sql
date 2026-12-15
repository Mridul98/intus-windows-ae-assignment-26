-- Fails if the mart lost or gained opportunities versus the source (fan-out / drop protection).
select 1
from (
    select
        (select count(*) from {{ ref('fct_sales_pipeline_health') }}) as mart_rows,
        (select count(*) from {{ ref('stg_opportunities') }}) as source_rows
)
where mart_rows <> source_rows
