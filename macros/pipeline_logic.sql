{# Maps a stage-name column to the business pipeline category. Stage lists live in dbt_project.yml vars. #}
{% macro pipeline_category(stage_column) -%}
    case
    {%- for category, stages in var('pipeline_stages').items() %}
        when {{ stage_column }} in ({{ stages | map('tojson') | join(', ') | replace('"', "'") }}) then '{{ category }}'
    {%- endfor %}
        else '{{ var("unknown_pipeline_category") }}'
    end
{%- endmacro %}

{# Task is open when it is not Completed. #}
{% macro is_open_task(status_column) -%}
    {{ status_column }} <> '{{ var("completed_task_status") }}'
{%- endmacro %}

{# Open task with a due date before the reporting date. #}
{% macro is_overdue_task(status_column, due_column) -%}
    {{ is_open_task(status_column) }} and {{ due_column }} is not null and {{ due_column }} < {{ reporting_date() }}
{%- endmacro %}

{# Owner roles that make an opportunity eligible. #}
{% macro eligible_owner_roles_sql(role_column) -%}
    {{ role_column }} in ({{ var('eligible_owner_roles') | map('tojson') | join(', ') | replace('"', "'") }})
{%- endmacro %}

{# Builds '; '-separated follow-up reasons using portable concat; null when no reason applies. #}
{% macro follow_up_reason_sql(stale_days) -%}
    {%- set joined -%}
        {{ dbt.concat([
            "case when days_in_current_stage > " ~ stale_days ~ " then '; Stale: no stage change in over " ~ stale_days ~ " days' else '' end",
            "case when overdue_task_count > 0 then '; Overdue tasks (' || cast(overdue_task_count as " ~ dbt.type_string() ~ ") || ')' else '' end",
            "case when not has_recent_followup then '; No recent follow-up activity' else '' end"
        ]) }}
    {%- endset -%}
    case
        when not (days_in_current_stage > {{ stale_days }} or overdue_task_count > 0 or not has_recent_followup) then null
        else {{ dbt.right(joined, dbt.length(joined) ~ ' - 2') }}
    end
{%- endmacro %}
