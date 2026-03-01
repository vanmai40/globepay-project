{{ config(materialized='table') }}

SELECT 
    external_ref AS transaction_key,
    ref AS ref_id,
    date_time::timestamp AS transaction_timestamp,
    state AS transaction_status,
    cvv_provided AS is_cvv_provided,
    amount AS transaction_amount_local,
    IFF(amount<0, 'REFUND', 'PAYMENT') AS transaction_type,
    country AS country_code,
    currency AS currency_code,
    rates AS fx_rates,
    GET(PARSE_JSON(rates), currency)::FLOAT AS currency_fx_rate
FROM 
    {{ ref('globepay_acceptance_report') }}