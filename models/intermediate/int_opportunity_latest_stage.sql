-- One row per opportunity that has stage history: its latest stage.
-- Ties on changed_at (e.g. OPP-020) are broken by the higher stage_event_id (the later-recorded event).
with ranked as (
    select
        opportunity_id,
        stage_name,
        changed_at,
        row_number() over (
            partition by opportunity_id
            order by changed_at desc, stage_event_id desc
        ) as rn
    from {{ ref('stg_stage_history') }}
)

select
    opportunity_id,
    stage_name as latest_stage,
    changed_at as latest_stage_changed_at
from ranked
where rn = 1
