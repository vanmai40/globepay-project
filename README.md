># Analytics Engineering Challenge Report
# Part 1: Source data modelling

## 1.1 Data exploration

**globepay_acceptance_report.csv** (11 columns)

| Column | Type | Description |
| :---- | :---- | :---- |
| `external_ref` | string | Unique transaction ID — the **join key** to Globepay Chargeback Report |
| `ref` | string | Secondary reference   |
| `status` | bool | Always `TRUE` in this table |
| `source` | string | Payment source. Always `GLOBALPAY` — the payment process |
| `date_time` | timestamp | Transaction time (range: **2019-01-01 to 2019-06-30**) |
| `state` | string | Transaction status. Values are: `ACCEPTED` (~70%) or `DECLINED` (~30%) |
| `cvv_provided` | bool | Was CVV provided.  mostly `FALSE` (only 40 of 5,430 transactions had CVV) |
| `amount` | float | Transaction amount in local currency. Ranges from -23.78 to 180,371.52, with 1 negative value |
| `country` | string | Country code, 6 countries: **US, UK, MX, FR, CA, AE** |
| `currency` | string | Currency code, examples: **USD, GBP, MXN, EUR, CAD** |
| `rates` | JSON string | FX rates at time of transaction relative to USD (CAD, EUR, MXN, USD, SGD, AUD, GBP) Local amount / fx_rate of local currency \= USD amount |

1 negative amount (-23.78 GBP) detected in transaction_amount_local. This likely represents a refund or adjustment.


**globepay_chargeback_report.csv** (4 columns)

| Column | Type | Description |
| :---- | :---- | :---- |
| `external_ref` | string | Unique transaction ID, Join key with acceptance report |
| `status` | bool | Always `TRUE` |
| `source` | string | Always `GLOBALPAY` |
| `chargeback` | bool | Whether the transaction was later disputed: `TRUE` (~4.1%) , `FALSE`  |

## 1.2 Data model Architecture
Staging layer will be the place source data are modelled, and one model per source file:
```
seeds/  
├── globepay_acceptance_report.csv  
└── globepay_chargeback_report.csv

models/  
├── staging/  
   ├── stg_globepay__acceptance.sql  
   └── stg_globepay__chargeback.sql
```


**Stg_globepay_acceptance.sql**

```sql
{{ config(materialized='table') }}

SELECT 
    external_ref AS transaction_key,
    ref AS ref_id,
    date_time::timestamp AS transaction_timestamp,
    state AS transaction_status,
    IFF(amount<0, 'REFUND', 'PAYMENT') AS transaction_type,
    cvv_provided AS is_cvv_provided,
    amount AS transaction_amount_local,
    country AS country_code,
    currency AS currency_code,
    rates AS fx_rates,
    GET(PARSE_JSON(rates), currency)::FLOAT AS currency_fx_rate
FROM 
    {{ ref('globepay_acceptance_report') }}
```

* Rename columns to snake_case, and make columns' name more descriptive  
* Cast types `date_time` → timestamp  
* Drop constant columns, these columns add zero analytical value — they can't be filtered, grouped, or aggregated  
  * `Status`: Always TRUE,   
  * `Source`:  Always "GLOBALPAY"  
* Extract `rates` JSON go get dedicated fx rate for local currency  
* Using `external_ref` as the grain of transactional identifier
* Deriving `transaction_type` to flag when transaction amount is negative

**Stg_globepay_chargeback.sql**

```sql
{{ config(materialized='table') }}

SELECT 
    external_ref AS transaction_key,
    chargeback AS is_chargeback
FROM 
    {{ ref('globepay_chargeback_report') }}
```

* Rename columns to snake_case, and make column name more descriptive  
* Drop constant columns with no analytical value
  * `Status`: Always TRUE,   
  * `Source`:  Always "GLOBALPAY"  

## 1.3 Lineage Graph

![](images/source_lineage.png)

## 1.4 Macros, Validation & Documentation
#### Macros
One macro is created for FX conversion to USD to avoid repeating the logic across models, as there is going to be frequent use of converting transaction amounts from local currency to USD as  USD to be the common/analytics currency.
If the curreny is USD the amount will be the same, if different, `USD amount  = amout / fx rate`

**amount_to_usd.sql**
```sql
{% macro AMOUNT_TO_USD(amount, local_currency, rates) %}
    CASE
        WHEN {{ local_currency }} = 'USD' THEN {{ amount }}
        ELSE ({{ amount }} / GET(PARSE_JSON({{ rates }}), {{ local_currency }}))::DECIMAL(20,2)
    END
{% endmacro %}
```

#### Data Validation (using dbt tests)

**Stg_globepay_acceptance.yml**

```yml
models:
 - name: stg_globepay_acceptance
   columns:
     - name: transaction_key
       tests:
         - unique
         - not_null
     - name: transaction_status
       tests:
         - accepted_values:
             arguments:
               values: ['ACCEPTED', 'DECLINED']
```

* `unique` + `not_null`: ensures every transaction is distinct, and every row has a `transaction_key` 
* `accepted_values`: ensures the status column only contains one of those two strings ('ACCEPTED', 'DECLINED')

**Stg_globepay_chargeback.yml**

```yml
models:
 - name: stg_globepay_chargeback
   columns:
     - name: transaction_key
       tests:
         - unique
         - not_null
         - relationships:
             arguments:
               to: ref('stg_globepay_acceptance')
               field: transaction_key
```

* `unique` + `not_null`: ensures every transaction is distinct, and every row has a `transaction_key`  
* `relationships`: this test is for data integrity check, which verifies that every `transaction_key` in `stg_globepay_chargeback` also exists in `stg_globepay_acceptance`.`transaction_key`

#### Documentation: 

Adding model and columns description to created yml files of the dedicated staging model

**Stg_globepay_acceptance.yml**

```yml
models:
  - name: stg_globepay_acceptance
    description: >
      Staged acceptance report from Globepay. One row per payment attempt.
      Covers 2019-01-01 to 2019-06-30 across 6 countries. Constant columns (status, source)
      from source have been dropped.
    columns:
      - name: transaction_key
        description: Unique transaction identifier. Primary key.
        tests:
          - unique
          - not_null
      - name: ref_id
        description: Globepay internal reference ID.
      - name: transaction_timestamp
        description: Timestamp of the transaction.
      - name: transaction_status
        description: Authorization result from the transaction.
        tests:
          - accepted_values:
              arguments:
                values: ['ACCEPTED', 'DECLINED']
      - name: transaction_amount_local
        description: Transaction amount in local currency.
      - name: transaction_type
        description: to differentiate if the transaction is REFUND (transaction_amount_local is negative) or PAYMENT
      - name: country_code
        description: Two-character ISO country code.
      - name: currency_code
        description: Three-character ISO currency code.
      - name: is_cvv_provided
        description: Whether CVV was submitted with the transaction.
      - name: currency_fx_rate
        description: FX rate of local currency of transaction.
      - name: fx_rates
        description: FX rates at time of transaction as a JSON string, relative to USD.
```

**Stg_globepay_chargeback.yml**

```yml
models:
  - name: stg_globepay_chargeback
    description: >
      Staged chargeback report from Globepay. One row per transaction.
      Joins with stg_globepay_acceptance via transaction_key.
    columns:
      - name: transaction_key
        description: Unique transaction identifier. Primary key and join key.
        tests:
          - unique
          - not_null
          - relationships:
              arguments:
                to: ref('stg_globepay_acceptance')
                field: transaction_key
      - name: is_chargeback
        description: TRUE if the transaction was later disputed.
```

# Part 2: Production table for analytics uses

Model: **fct_globepay_transactions.sql**

```sql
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
```

* `transaction_date:` to enables time-based aggregations (daily, weekly, monthly) without needing to truncate on every query  
* `is_accepted`:  boolean column simplifies acceptance rate calculation, also can be used inversely to identify declined transactions.
* `transaction_amount_usd`: Derived from  `transaction_amount_local` using macro **`amount_to_usd.sql`**.  to normalize amounts across 5 different currencies into a single comparable currency (USD)  
* `is_chargeback`: Using a left join with `stg_globepay_chargeback` is intentionally to preserve all acceptance records, and any `NULL` records in this column could help finding  missing chargeback transactions data.
* `country`: translated from `country_code` into country name with data from addition seed `country_codes.csv`  
* Cluster by `transaction_date` & `country`: as analytics uses going to be aggregated over time column, so `transaction_date` is clustered first as the higher-cardinality field, `country` as the second key further prunes partitions when filtering by country  
* `Currency_fx_rate is added in case analyst want to double check the converted transaction_amount_usd`

**Model lineage**
![](images/mart_lineage.png)

## Q1. What is the acceptance rate over time?

**Sample query to find acceptance rate MoM**
```sql
SELECT 
    -- transaction_date,
    -- date_trunc('week', transaction_date) as week,
    date_trunc('month', transaction_date) AS month,
    count(*) AS total_transactions,
    sum(iff(is_accepted, 1, 0)) AS accepted_transactions,
    round(sum(iff(is_accepted, 1, 0))/ count(*), 2) AS acceptance_rate
FROM 
    fct_globepay_transactions
GROUP BY ALL
ORDER BY month
```

**Query result**
![](images/q1.png)

## Q2. Countries Where Declined Transactions Exceeded $25M
**Query**
```sql
SELECT 
    country,
    count(*) AS declined_transactions,
    round(sum(transaction_amount_usd), 2) AS total_declined_usd
FROM 
    fct_globepay_transactions
WHERE TRUE
  AND is_accepted = FALSE -- to filter for declined transactions
  AND transaction_type = 'PAYMENT'  -- to filter for PAYMENT transactions, not REFUND
GROUP BY ALL
HAVING sum(transaction_amount_usd) > 25000000 -- second filter for total declined amount > $25M
ORDER BY total_declined_usd DESC
```
**Query result** 
![](images/q2.png)

## Q3. Transactions Missing Chargeback Data
```sql
SELECT 
    transaction_key,
    transaction_timestamp,
    transaction_status,
    country,
    currency_code,
    transaction_amount_local,
    transaction_amount_usd
FROM 
    fct_globepay_transactions
WHERE is_chargeback IS NULL -- this logic to check for row where charback data is missing
```
**Query result**: no data returned, as all transactions have chargeback data populated