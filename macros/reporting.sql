{# Single source of truth for the reporting date (override: --vars '{reporting_date: "YYYY-MM-DD"}'). #}
{% macro reporting_date() -%}
    cast('{{ var("reporting_date") }}' as date)
{%- endmacro %}

{# Whole calendar days from a date/timestamp column to the reporting date. #}
{% macro days_to_reporting_date(column) -%}
    {{ dbt.datediff('cast(' ~ column ~ ' as date)', reporting_date(), 'day') | trim }}
{%- endmacro %}
