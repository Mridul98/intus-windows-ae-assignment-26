-- One row per opportunity that has at least one task. Logic via macros (see macros/).
select
    opportunity_id,
    count(*) as total_task_count,
    sum(case when {{ is_open_task('task_status') }} then 1 else 0 end) as open_task_count,
    sum(case when {{ is_overdue_task('task_status', 'due_date') }} then 1 else 0 end) as overdue_task_count,
    max(completed_at) as latest_completed_at,
    max(created_at) as latest_created_at,
    -- Completed work wins; with no completed task, fall back to latest task creation.
    coalesce(max(completed_at), max(created_at)) as latest_task_activity_at
from {{ ref('stg_tasks') }}
where opportunity_id is not null
group by opportunity_id
