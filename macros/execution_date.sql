{% macro execution_date() %}
    {% if var("execution_date", none) is not none %}
        '{{ var("execution_date") }}'::date
    {% else %}
        {{ run_started_at.date() }}
    {% endif %}
{% endmacro %}
