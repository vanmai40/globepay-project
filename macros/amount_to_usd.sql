{% macro AMOUNT_TO_USD(amount, local_currency, rates) %}
    CASE
        WHEN {{ local_currency }} = 'USD' THEN {{ amount }}
        ELSE ({{ amount }} / GET(PARSE_JSON({{ rates }}), {{ local_currency }}))::DECIMAL(20,2)
    END
{% endmacro %}

