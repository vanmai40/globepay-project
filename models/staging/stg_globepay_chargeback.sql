{{ config(materialized='table') }}

SELECT 
    external_ref AS transaction_key,
    chargeback AS is_chargeback
FROM 
    {{ ref('globepay_chargeback_report') }}