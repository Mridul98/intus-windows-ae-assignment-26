-- Grain: one row per opportunity (test records are flagged and made ineligible, not dropped).
-- Business rules live in macros/ and thresholds in dbt_project.yml vars.
{% set stale_days = var('stale_after_days') %}
{% set recent_days = var('recent_followup_days') %}

with opps as (
    select * from {{ ref('stg_opportunities') }}
),

people as (
    select * from {{ ref('stg_sales_people') }}
),

stage as (
    select * from {{ ref('int_opportunity_latest_stage') }}
),

tasks as (
    select * from {{ ref('int_opportunity_task_summary') }}
),

joined as (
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
        {{ days_to_reporting_date('s.latest_stage_changed_at') }} as days_in_current_stage,
        coalesce(t.open_task_count, 0) as open_task_count,
        coalesce(t.overdue_task_count, 0) as overdue_task_count,
        t.latest_task_activity_at,
        {{ days_to_reporting_date('t.latest_task_activity_at') }} as days_since_last_task_activity
    from opps o
    left join people p on o.owner_id = p.employee_id
    left join stage s on o.opportunity_id = s.opportunity_id
    left join tasks t on o.opportunity_id = t.opportunity_id
),

flagged as (
    select
        *,
        (
            not is_test_record
            and coalesce(owner_is_active, false)
            and coalesce({{ eligible_owner_roles_sql('owner_role') }}, false)
            and pipeline_category = 'active'
        ) as is_eligible_active,
        coalesce(days_since_last_task_activity <= {{ recent_days }}, false) as has_recent_followup
    from joined
),

final as (
    select
        *,
        (is_eligible_active and days_in_current_stage > {{ stale_days }}) as is_stale
    from flagged
)

select
    opportunity_id,
    opportunity_name,
    owner_id,
    owner_name,
    owner_role,
    owner_is_active,
    team_lead,
    latest_stage,
    pipeline_category,
    opportunity_amount,
    created_date,
    is_test_record,
    latest_stage_changed_at,
    days_in_current_stage,
    is_eligible_active,
    is_stale,
    open_task_count,
    overdue_task_count,
    latest_task_activity_at,
    days_since_last_task_activity,
    has_recent_followup,
    (is_eligible_active and (is_stale or overdue_task_count > 0 or not has_recent_followup)) as requires_follow_up,
    case
        when not is_eligible_active then null
        else {{ follow_up_reason_sql(stale_days) }}
    end as follow_up_reason
from final
