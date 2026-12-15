-- Fails (returns rows) if flags contradict each other or the business definitions.
select opportunity_id
from {{ ref('fct_sales_pipeline_health') }}
where
    (is_stale and not is_eligible_active)
    or (requires_follow_up and not is_eligible_active)
    or (is_eligible_active and pipeline_category <> 'active')
    or (is_eligible_active and (is_test_record or not coalesce(owner_is_active, false)))
    or (requires_follow_up and follow_up_reason is null)
    or (not requires_follow_up and follow_up_reason is not null)
    or (overdue_task_count > open_task_count)
    or days_in_current_stage < 0
