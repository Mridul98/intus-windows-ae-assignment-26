select
    stage_event_id,
    opportunity_id,
    stage_name,
    cast(changed_at as timestamp) as changed_at
from {{ ref('src_opportunity_stage_history') }}
