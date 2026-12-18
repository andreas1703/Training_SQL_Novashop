CREATE OR REPLACE TEMP TABLE products_prepared AS
WITH order_prices AS (
  SELECT
    TRIM(UPPER(product_id)) AS product_id,
    SAFE_CAST(
      REPLACE(REGEXP_REPLACE(CAST(unit_price AS STRING), r'[^0-9,.-]', ''), ',', '.')
      AS NUMERIC
    ) AS clean_price
  FROM `project-5e968e62-dcff-4e19-80f.NovaShop.orders`
  WHERE unit_price IS NOT NULL
),
counted AS (
  SELECT
    product_id,
    clean_price,
    ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY COUNT(*) DESC) AS rn
  FROM order_prices
  WHERE clean_price IS NOT NULL AND clean_price > 0
  GROUP BY product_id, clean_price
),
order_mode AS (
  SELECT
    product_id,
    clean_price AS mode_price
  FROM counted
  WHERE rn = 1
),
parsed AS (
  SELECT
    p.* EXCEPT(product_name, category, unit_price, currency),
    TRIM(p.product_name) AS product_name,
    CASE
      WHEN LOWER(p.product_name) LIKE '%air fryer%' THEN 'Home'
      WHEN LOWER(TRIM(p.category)) IN ('electronics', 'electronic', 'elektronika') THEN 'Electronics'
      WHEN LOWER(TRIM(p.category)) IN ('home', 'home & kitchen', 'home and kitchen') THEN 'Home'
      WHEN LOWER(TRIM(p.category)) IN ('sport', 'sports') THEN 'Sport'
      WHEN LOWER(TRIM(p.category)) IN ('office', 'office supplies', 'kancelář') THEN 'Office'
      WHEN LOWER(TRIM(p.category)) IN ('garden', 'zahrada') THEN 'Garden'
      ELSE TRIM(p.category)
    END AS category,
    CASE
      WHEN SAFE_CAST(REPLACE(REGEXP_REPLACE(CAST(p.unit_price AS STRING), r'[^0-9,.-]', ''), ',', '.') AS NUMERIC) IS NULL
        THEN o.mode_price
      WHEN SAFE_CAST(REPLACE(REGEXP_REPLACE(CAST(p.unit_price AS STRING), r'[^0-9,.-]', ''), ',', '.') AS NUMERIC) < 0
        THEN ABS(SAFE_CAST(REPLACE(REGEXP_REPLACE(CAST(p.unit_price AS STRING), r'[^0-9,.-]', ''), ',', '.') AS NUMERIC))
      ELSE SAFE_CAST(REPLACE(REGEXP_REPLACE(CAST(p.unit_price AS STRING), r'[^0-9,.-]', ''), ',', '.') AS NUMERIC)
    END AS unit_price,
    CASE
      WHEN LOWER(TRIM(p.currency)) IN ('czk', 'kč') THEN 'CZK'
      WHEN LOWER(TRIM(p.currency)) IN ('eur', '€') THEN 'EUR'
      ELSE UPPER(TRIM(p.currency))
    END AS currency
  FROM `project-5e968e62-dcff-4e19-80f.NovaShop.products` AS p
  LEFT JOIN order_mode AS o
    ON TRIM(UPPER(p.product_id)) = o.product_id
)
SELECT * FROM parsed;

CREATE OR REPLACE TABLE
`project-5e968e62-dcff-4e19-80f.NovaShop_silver.products_incorrect`
AS
SELECT * EXCEPT(unit_price), CAST(unit_price AS STRING) AS unit_price
FROM products_prepared
WHERE UPPER(TRIM(product_id)) = 'P041'
   OR UPPER(TRIM(product_name)) LIKE '%TEST PRODUCT%'
   OR unit_price IS NULL
   OR unit_price <= 0
   OR category IS NULL OR TRIM(category) = '' OR LOWER(TRIM(category)) IN ('null', 'n/a');

CREATE OR REPLACE TABLE
`project-5e968e62-dcff-4e19-80f.NovaShop_silver.products`
AS
WITH dedup AS (
  SELECT
    *,
    ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY unit_price ASC) AS rn
  FROM products_prepared
  WHERE NOT (UPPER(TRIM(product_id)) = 'P041' OR UPPER(TRIM(product_name)) LIKE '%TEST PRODUCT%')
    AND unit_price IS NOT NULL
    AND unit_price > 0
    AND category IS NOT NULL AND TRIM(category) != '' AND LOWER(TRIM(category)) NOT IN ('null', 'n/a')
)
SELECT
  * EXCEPT(rn),
  CASE WHEN currency = 'EUR' THEN unit_price * 25 ELSE unit_price END AS unit_price_czk
FROM dedup
WHERE rn = 1;