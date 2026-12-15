{% test non_negative(model, column_name) %}
select {{ dbt_utils.star(model) }} from {{ model }} where {{ column_name }} < 0
{% endtest %}
