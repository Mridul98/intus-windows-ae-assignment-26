-- One row per opportunity: owner, latest stage and task rollup joined on, plus day counts
-- measured against the reporting date. Business flags are added downstream.
select
    o.opportunity_id,
    o.opportunity_name,
    o.owner_id,
    p.employee_name as owner_name,
    p.role as owner_role,
    p.is_active as owner_is_active,
    p.team_lead,
    s.latest_stage,
    {{ pipeline_category('s.latest_stage') }} as pipeline_category,
    o.amount as opportunity_amount,
    cast(o.created_at as date) as created_date,
    o.is_test_record,
    s.latest_stage_changed_at,
    {{ days_to_reporting_date('s.latest_stage_changed_at') }}
        as days_in_current_stage,
    coalesce(t.open_task_count, 0) as open_task_count,
    coalesce(t.overdue_task_count, 0) as overdue_task_count,
    t.latest_task_activity_at,
    {{ days_to_reporting_date('t.latest_task_activity_at') }}
        as days_since_last_task_activity
from {{ ref('stg_opportunities') }} as o
left join {{ ref('stg_sales_people') }} as p on o.owner_id = p.employee_id
left join {{ ref('int_opportunity_latest_stage') }} as s on o.opportunity_id = s.opportunity_id
left join {{ ref('int_opportunity_task_summary') }} as t on o.opportunity_id = t.opportunity_id
