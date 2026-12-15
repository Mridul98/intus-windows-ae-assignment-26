-- Adds the two base flags that the mart's stale and follow-up logic builds on.
select
    {{ dbt_utils.star(ref('int_opportunity_enriched')) }},
    (
        not is_test_record
        and coalesce(owner_is_active, false)
        and coalesce({{ eligible_owner_roles_sql('owner_role') }}, false)
        and pipeline_category = 'active'
    ) as is_eligible_active,
    coalesce(days_since_last_task_activity <= {{ var('recent_followup_days') }}, false) as has_recent_followup
from {{ ref('int_opportunity_enriched') }}
