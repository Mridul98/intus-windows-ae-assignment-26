-- Tasks without an opportunity_id (orphans) are kept here and dropped downstream by the join.
select
    task_id,
    opportunity_id,
    task_status,
    cast(created_at as timestamp) as created_at,
    cast(due_date as date) as due_date,
    cast(completed_at as timestamp) as completed_at
from {{ ref('src_crm_tasks') }}
