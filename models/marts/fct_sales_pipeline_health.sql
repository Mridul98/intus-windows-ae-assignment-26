-- Grain: one row per opportunity (test records are flagged and made ineligible, not dropped).
-- Business rules live in macros/ and thresholds in dbt_project.yml vars.
{% set stale_days = var('stale_after_days') %}

select
    {{ dbt_utils.star(ref('int_opportunity_flags')) }},
    (is_eligible_active and days_in_current_stage > {{ stale_days }}) as is_stale,
    (
        is_eligible_active
        and (days_in_current_stage > {{ stale_days }} or overdue_task_count > 0 or not has_recent_followup)
    ) as requires_follow_up,
    case
        when not is_eligible_active then null
        else {{ follow_up_reason_sql(stale_days) }}
    end as follow_up_reason
from {{ ref('int_opportunity_flags') }}
