{{ config(
    materialized='table',
    cluster_by=['transaction_date', 'country']
    ) 
}}

SELECT 
    cc.country_name AS country,
    a.transaction_key,
    a.ref_id,
    a.transaction_timestamp,
    a.transaction_timestamp::date AS transaction_date,
    a.transaction_status,
    a.transaction_type,
    iff(a.transaction_status = 'ACCEPTED', TRUE, FALSE) AS is_accepted,
    a.is_cvv_provided,
    a.transaction_amount_local, 
    {{ AMOUNT_TO_USD('a.transaction_amount_local', 'a.currency_code', 'a.fx_rates') }} AS transaction_amount_usd,
    a.currency_fx_rate,
    a.currency_code,
    c.is_chargeback
FROM 
    {{ ref('stg_globepay_acceptance') }} AS a
LEFT JOIN 
    {{ ref('stg_globepay_chargeback') }} AS c USING(transaction_key)
LEFT JOIN 
    {{ ref('country_codes')}} cc USING(country_code)
    --a static seed CSV mapping 2-character ISO country codes to full country names
