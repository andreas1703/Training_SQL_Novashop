-- =====================================================
-- 1. CUSTOMERS: BRONZE -> SILVER
-- =====================================================

-- STEP 1: Load from raw, remove full duplicates and the test customer
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
AS
SELECT DISTINCT *
FROM `project-5e968e62-dcff-4e19-80f.NovaShop.customers`
WHERE TRIM(UPPER(CAST(customer_id AS STRING))) != 'C9998';

-- STEP 2: Email: placeholders -> NULL, lowercase, validity flag
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
AS
WITH e AS (
  SELECT
    * EXCEPT (email),
    CASE
      WHEN email IS NULL THEN NULL
      WHEN TRIM(CAST(email AS STRING)) IN ('', '-') THEN NULL
      WHEN LOWER(TRIM(CAST(email AS STRING))) IN ('n/a', 'null') THEN NULL
      ELSE LOWER(TRIM(CAST(email AS STRING)))
    END AS email_clean
  FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
)
SELECT
  * EXCEPT (email_clean),
  IF(
    REGEXP_CONTAINS(email_clean, r'^[^@\s]+@[^@\s]+\.[a-z]{2,}$'),
    email_clean,
    NULL
  ) AS email,
  COALESCE(REGEXP_CONTAINS(email_clean, r'^[^@\s]+@[^@\s]+\.[a-z]{2,}$'), FALSE) AS email_valid
FROM e;

-- STEP 3: Registration date: formats, invalid -> NULL + flag
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
AS
WITH d AS (
  SELECT
    *,
    COALESCE(
      SAFE.PARSE_DATE('%Y-%m-%d', TRIM(CAST(registration_date AS STRING))),
      SAFE.PARSE_DATE('%d.%m.%Y', TRIM(CAST(registration_date AS STRING))),
      SAFE.PARSE_DATE('%m/%d/%Y', TRIM(CAST(registration_date AS STRING))),
      SAFE.PARSE_DATE('%d %b %Y', TRIM(CAST(registration_date AS STRING))),
      SAFE.PARSE_DATE('%Y-%m-%d', SUBSTR(TRIM(CAST(registration_date AS STRING)), 1, 10))
    ) AS reg_date
  FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
)
SELECT
  * EXCEPT (registration_date, reg_date),
  IF(reg_date BETWEEN DATE '2000-01-01' AND CURRENT_DATE(), reg_date, NULL) AS registration_date,
  COALESCE(reg_date BETWEEN DATE '2000-01-01' AND CURRENT_DATE(), FALSE) AS registration_date_valid
FROM d;

-- STEP 4: Names -> proper case, city -> reference list
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
AS
WITH k AS (
  SELECT
    *,
    LOWER(REGEXP_REPLACE(NORMALIZE(TRIM(CAST(city AS STRING)), NFD), r'\pM', '')) AS city_key
  FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
)
SELECT
  * EXCEPT (first_name, last_name, city, city_key),
  NULLIF(INITCAP(TRIM(CAST(first_name AS STRING))), '') AS first_name,
  NULLIF(INITCAP(TRIM(CAST(last_name AS STRING))), '') AS last_name,
  CASE
    WHEN city_key IS NULL OR city_key = '' THEN 'Unknown'
    WHEN city_key IN ('praha', 'prague', 'praha 4') THEN 'Praha'
    WHEN city_key = 'brno' THEN 'Brno'
    WHEN city_key = 'ostrava' THEN 'Ostrava'
    WHEN city_key = 'plzen' THEN 'Plzeň'
    WHEN city_key = 'olomouc' THEN 'Olomouc'
    WHEN city_key = 'pardubice' THEN 'Pardubice'
    WHEN city_key = 'liberec' THEN 'Liberec'
    WHEN city_key = 'hradec kralove' THEN 'Hradec Králové'
    WHEN city_key = 'ceske budejovice' THEN 'České Budějovice'
    ELSE INITCAP(TRIM(CAST(city AS STRING)))
  END AS city
FROM k;

-- STEP 5: Phone -> +420XXXXXXXXX, anything else -> NULL
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
AS
WITH p AS (
  SELECT *, REGEXP_REPLACE(CAST(phone AS STRING), r'\D', '') AS phone_digits
  FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
)
SELECT
  * EXCEPT (phone, phone_digits),
  CASE
    WHEN LENGTH(phone_digits) = 9 THEN CONCAT('+420', phone_digits)
    WHEN LENGTH(phone_digits) = 12 AND STARTS_WITH(phone_digits, '420') THEN CONCAT('+', phone_digits)
    WHEN LENGTH(phone_digits) = 14 AND STARTS_WITH(phone_digits, '00420') THEN CONCAT('+', SUBSTR(phone_digits, 3))
    ELSE NULL
  END AS phone
FROM p;

-- STEP 6: is_vip -> BOOL (empty = FALSE)
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
AS
SELECT
  * EXCEPT (is_vip),
  COALESCE(LOWER(TRIM(CAST(is_vip AS STRING))) IN ('1', 'true', 'y', 'yes'), FALSE) AS is_vip
FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`;

-- STEP 7: Repeat registrations mapping
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customer_id_map`
AS
WITH g AS (
  SELECT
    TRIM(UPPER(CAST(customer_id AS STRING))) AS customer_id,
    FIRST_VALUE(TRIM(UPPER(CAST(customer_id AS STRING)))) OVER (
      PARTITION BY email, LOWER(first_name), LOWER(last_name)
      ORDER BY registration_date DESC NULLS LAST, customer_id DESC
    ) AS keep_id
  FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
  WHERE email IS NOT NULL
)
SELECT customer_id AS old_id, keep_id AS new_id
FROM g
WHERE customer_id != keep_id;

-- STEP 8: Drop mapped duplicates from customers
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
AS
SELECT c.*
FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers` AS c
LEFT JOIN `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customer_id_map` AS m
  ON TRIM(UPPER(CAST(c.customer_id AS STRING))) = m.old_id
WHERE m.old_id IS NULL;

-- STEP 9: Audit view for customer data quality issues
CREATE OR REPLACE VIEW `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers_issues`
AS
SELECT *
FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
WHERE NOT email_valid
   OR NOT registration_date_valid
   OR phone IS NULL
   OR city = 'Unknown';


-- =====================================================
-- 2. PRODUCTS: BRONZE -> SILVER
-- =====================================================

CREATE OR REPLACE TEMP TABLE products_bronze_parsed AS
SELECT
  TRIM(UPPER(CAST(product_id AS STRING))) AS product_id,
  TRIM(CAST(product_name AS STRING)) AS product_name,
  TRIM(CAST(category AS STRING)) AS raw_category,
  CAST(unit_price AS STRING) AS raw_unit_price,
  CAST(currency AS STRING) AS raw_currency,
  SAFE_CAST(
    CASE
      WHEN REGEXP_CONTAINS(REGEXP_REPLACE(CAST(unit_price AS STRING), r'[^0-9,.-]', ''), r',.*\.')
        THEN REGEXP_REPLACE(REGEXP_REPLACE(CAST(unit_price AS STRING), r'[^0-9,.-]', ''), r',', '')
      ELSE REPLACE(REGEXP_REPLACE(CAST(unit_price AS STRING), r'[^0-9,.-]', ''), ',', '.')
    END AS NUMERIC
  ) AS parsed_price,
  CASE
    WHEN LOWER(TRIM(CAST(currency AS STRING))) IN ('czk', 'kč') THEN 'CZK'
    WHEN LOWER(TRIM(CAST(currency AS STRING))) IN ('eur', '€') THEN 'EUR'
    ELSE UPPER(TRIM(CAST(currency AS STRING)))
  END AS currency
FROM `project-5e968e62-dcff-4e19-80f.NovaShop.products`;

-- Quarantine table from bronze
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.products_incorrect`
AS
SELECT
  product_id,
  product_name,
  raw_category,
  raw_unit_price,
  parsed_price,
  raw_currency,
  currency,
  CASE
    WHEN product_id = 'P041' OR UPPER(product_name) LIKE '%TEST PRODUCT%' THEN 'test_product'
    WHEN parsed_price IS NULL THEN 'missing_or_unparseable_price'
    WHEN parsed_price < 0 THEN 'negative_price'
    WHEN parsed_price = 0 THEN 'zero_price'
    WHEN raw_category IS NULL OR raw_category = '' OR LOWER(raw_category) IN ('null', 'n/a') THEN 'missing_category'
    ELSE 'other_issue'
  END AS error_reason
FROM products_bronze_parsed
WHERE product_id = 'P041'
   OR UPPER(product_name) LIKE '%TEST PRODUCT%'
   OR parsed_price IS NULL
   OR parsed_price < 0
   OR parsed_price = 0
   OR raw_category IS NULL
   OR raw_category = ''
   OR LOWER(raw_category) IN ('null', 'n/a');

-- Clean Silver products
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.products`
AS
WITH order_prices AS (
  SELECT
    TRIM(UPPER(CAST(product_id AS STRING))) AS product_id,
    SAFE_CAST(
      CASE
        WHEN REGEXP_CONTAINS(REGEXP_REPLACE(CAST(unit_price AS STRING), r'[^0-9,.-]', ''), r',.*\.')
          THEN REGEXP_REPLACE(REGEXP_REPLACE(CAST(unit_price AS STRING), r'[^0-9,.-]', ''), r',', '')
        ELSE REPLACE(REGEXP_REPLACE(CAST(unit_price AS STRING), r'[^0-9,.-]', ''), ',', '.')
      END AS NUMERIC
    ) AS clean_price
  FROM `project-5e968e62-dcff-4e19-80f.NovaShop.orders`
  WHERE unit_price IS NOT NULL
),
counted AS (
  SELECT
    product_id,
    clean_price,
    ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY COUNT(*) DESC, clean_price ASC) AS rn
  FROM order_prices
  WHERE clean_price IS NOT NULL AND clean_price > 0
  GROUP BY product_id, clean_price
),
order_mode AS (
  SELECT product_id, clean_price AS mode_price
  FROM counted
  WHERE rn = 1
),
fixed_prices AS (
  SELECT
    b.product_id,
    b.product_name,
    b.raw_category,
    b.raw_unit_price,
    b.currency,
    CASE
      WHEN b.parsed_price IS NULL THEN o.mode_price
      WHEN b.parsed_price < 0 THEN ABS(b.parsed_price)
      ELSE b.parsed_price
    END AS unit_price
  FROM products_bronze_parsed AS b
  LEFT JOIN order_mode AS o
    ON b.product_id = o.product_id
  WHERE NOT (b.product_id = 'P041' OR UPPER(b.product_name) LIKE '%TEST PRODUCT%')
),
normalized AS (
  SELECT
    product_id,
    product_name,
    CASE
      WHEN LOWER(product_name) LIKE '%air fryer%' THEN 'Home'
      WHEN LOWER(raw_category) IN ('electronics', 'electronic', 'elektronika') THEN 'Electronics'
      WHEN LOWER(raw_category) IN ('home', 'home & kitchen', 'home and kitchen') THEN 'Home'
      WHEN LOWER(raw_category) IN ('sport', 'sports') THEN 'Sport'
      WHEN LOWER(raw_category) IN ('office', 'office supplies', 'kancelář') THEN 'Office'
      WHEN LOWER(raw_category) IN ('garden', 'zahrada') THEN 'Garden'
      ELSE 'Other'
    END AS category,
    unit_price,
    currency,
    raw_unit_price,
    ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY unit_price ASC, raw_unit_price ASC) AS rn
  FROM fixed_prices
  WHERE unit_price IS NOT NULL AND unit_price > 0
)
SELECT
  product_id,
  product_name,
  category,
  unit_price,
  currency,
  CASE WHEN currency = 'EUR' THEN unit_price * 25 ELSE unit_price END AS unit_price_czk
FROM normalized
WHERE rn = 1;


-- =====================================================
-- 3. ORDERS: BRONZE -> SILVER
-- =====================================================

CREATE TEMP TABLE orders_normalized AS
WITH explicit_customer_map AS (
  SELECT old_id, new_id
  FROM UNNEST([
    STRUCT('C0301' AS old_id, 'C0218' AS new_id),
    STRUCT('C0302' AS old_id, 'C0272' AS new_id),
    STRUCT('C0303' AS old_id, 'C0202' AS new_id),
    STRUCT('C0304' AS old_id, 'C0246' AS new_id),
    STRUCT('C0305' AS old_id, 'C0051' AS new_id),
    STRUCT('C0306' AS old_id, 'C0232' AS new_id)
  ])
)
SELECT DISTINCT
  TRIM(CAST(order_id AS STRING)) AS order_id,
  COALESCE(
    m.new_id,
    d.new_id,
    NULLIF(TRIM(UPPER(CAST(o.customer_id AS STRING))), '')
  ) AS customer_id,
  NULLIF(TRIM(UPPER(CAST(o.product_id AS STRING))), '') AS product_id,
  COALESCE(
    SAFE.PARSE_DATE('%Y-%m-%d', TRIM(CAST(o.order_date AS STRING))),
    SAFE.PARSE_DATE('%d.%m.%Y', TRIM(CAST(o.order_date AS STRING))),
    SAFE.PARSE_DATE('%m/%d/%Y', TRIM(CAST(o.order_date AS STRING))),
    SAFE.PARSE_DATE('%Y/%m/%d', TRIM(CAST(o.order_date AS STRING))),
    SAFE.PARSE_DATE('%d %b %Y', TRIM(CAST(o.order_date AS STRING))),
    SAFE.PARSE_DATE('%Y-%m-%d', SUBSTR(TRIM(CAST(o.order_date AS STRING)), 1, 10))
  ) AS order_date,
  COALESCE(
    SAFE.PARSE_DATE('%Y-%m-%d', TRIM(CAST(o.ship_date AS STRING))),
    SAFE.PARSE_DATE('%d.%m.%Y', TRIM(CAST(o.ship_date AS STRING))),
    SAFE.PARSE_DATE('%m/%d/%Y', TRIM(CAST(o.ship_date AS STRING))),
    SAFE.PARSE_DATE('%Y/%m/%d', TRIM(CAST(o.ship_date AS STRING))),
    SAFE.PARSE_DATE('%d %b %Y', TRIM(CAST(o.ship_date AS STRING))),
    SAFE.PARSE_DATE('%Y-%m-%d', SUBSTR(TRIM(CAST(o.ship_date AS STRING)), 1, 10))
  ) AS raw_ship_date,
  SAFE_CAST(
    CASE
      WHEN LOWER(TRIM(CAST(o.quantity AS STRING))) IN ('one', '1') THEN '1'
      WHEN LOWER(TRIM(CAST(o.quantity AS STRING))) IN ('two', '2') THEN '2'
      WHEN LOWER(TRIM(CAST(o.quantity AS STRING))) IN ('three', '3') THEN '3'
      WHEN LOWER(TRIM(CAST(o.quantity AS STRING))) IN ('four', '4') THEN '4'
      WHEN LOWER(TRIM(CAST(o.quantity AS STRING))) IN ('five', '5') THEN '5'
      ELSE REGEXP_EXTRACT(TRIM(CAST(o.quantity AS STRING)), r'-?\d+')
    END AS INT64
  ) AS raw_quantity,
  CAST(o.unit_price AS STRING) AS raw_unit_price,
  SAFE_CAST(
    CASE
      WHEN REGEXP_CONTAINS(REGEXP_REPLACE(CAST(o.unit_price AS STRING), r'[^0-9,.-]', ''), r',.*\.')
        THEN REGEXP_REPLACE(REGEXP_REPLACE(CAST(o.unit_price AS STRING), r'[^0-9,.-]', ''), r',', '')
      ELSE REPLACE(REGEXP_REPLACE(CAST(o.unit_price AS STRING), r'[^0-9,.-]', ''), ',', '.')
    END AS NUMERIC
  ) AS parsed_unit_price,
  CASE
    WHEN o.discount IS NULL OR TRIM(CAST(o.discount AS STRING)) = '' THEN 0.0
    ELSE COALESCE(
      SAFE_CAST(REPLACE(TRIM(CAST(o.discount AS STRING)), '%', '') AS FLOAT64)
      / CASE
          WHEN SAFE_CAST(REPLACE(TRIM(CAST(o.discount AS STRING)), '%', '') AS FLOAT64) > 1 THEN 100.0
          ELSE 1.0
        END,
      0.0
    )
  END AS discount,
  SAFE_CAST(
    CASE
      WHEN REGEXP_CONTAINS(REGEXP_REPLACE(CAST(o.total_amount AS STRING), r'[^0-9,.-]', ''), r',.*\.')
        THEN REGEXP_REPLACE(REGEXP_REPLACE(CAST(o.total_amount AS STRING), r'[^0-9,.-]', ''), r',', '')
      ELSE REPLACE(REGEXP_REPLACE(CAST(o.total_amount AS STRING), r'[^0-9,.-]', ''), ',', '.')
    END AS NUMERIC
  ) AS raw_total_amount,
  CASE
    WHEN LOWER(TRIM(CAST(o.currency AS STRING))) IN ('czk', 'kč') THEN 'CZK'
    WHEN LOWER(TRIM(CAST(o.currency AS STRING))) IN ('eur', '€') THEN 'EUR'
    ELSE UPPER(TRIM(CAST(o.currency AS STRING)))
  END AS currency,
  CASE
    WHEN o.status IS NULL OR TRIM(CAST(o.status AS STRING)) = '' THEN 'unknown'
    WHEN LOWER(TRIM(CAST(o.status AS STRING))) IN ('delivered', 'doručeno') THEN 'delivered'
    WHEN LOWER(TRIM(CAST(o.status AS STRING))) = 'shipped' THEN 'shipped'
    WHEN LOWER(TRIM(CAST(o.status AS STRING))) IN ('cancelled', 'canceled', 'zrušeno') THEN 'cancelled'
    WHEN LOWER(TRIM(CAST(o.status AS STRING))) IN ('returned', 'vráceno') THEN 'returned'
    WHEN LOWER(TRIM(CAST(o.status AS STRING))) IN ('pending', 'new') THEN 'pending'
    ELSE 'unknown'
  END AS status,
  CASE
    WHEN o.payment_method IS NULL OR TRIM(CAST(o.payment_method AS STRING)) = '' THEN 'unknown'
    WHEN LOWER(TRIM(CAST(o.payment_method AS STRING))) IN ('card', 'credit card', 'karta') THEN 'card'
    WHEN LOWER(TRIM(CAST(o.payment_method AS STRING))) IN ('cod', 'cash on delivery', 'dobírka') THEN 'cod'
    WHEN LOWER(TRIM(CAST(o.payment_method AS STRING))) IN ('bank transfer', 'bank_transfer', 'převod') THEN 'bank_transfer'
    WHEN LOWER(TRIM(CAST(o.payment_method AS STRING))) = 'paypal' THEN 'paypal'
    ELSE 'other'
  END AS payment_method
FROM `project-5e968e62-dcff-4e19-80f.NovaShop.orders` AS o
LEFT JOIN explicit_customer_map AS m
  ON TRIM(UPPER(CAST(o.customer_id AS STRING))) = m.old_id
LEFT JOIN `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customer_id_map` AS d
  ON TRIM(UPPER(CAST(o.customer_id AS STRING))) = d.old_id;

CREATE TEMP TABLE orders_dedup AS
SELECT
  * EXCEPT(rn_order, raw_quantity)
FROM (
  SELECT
    *,
    (raw_quantity < 0) AS negative_quantity_flag,
    ABS(raw_quantity) AS quantity,
    ROW_NUMBER() OVER (
      PARTITION BY order_id
      ORDER BY
        CASE status
          WHEN 'delivered' THEN 1
          WHEN 'shipped'   THEN 2
          WHEN 'pending'   THEN 3
          WHEN 'returned'  THEN 4
          WHEN 'cancelled' THEN 5
          ELSE 6
        END ASC,
        raw_ship_date DESC NULLS LAST,
        order_date DESC NULLS LAST
    ) AS rn_order
  FROM orders_normalized
)
WHERE rn_order = 1;

CREATE TEMP TABLE orders_enriched AS
WITH base AS (
  SELECT
    o.order_id,
    o.customer_id,
    o.product_id,
    o.order_date,
    CASE
      WHEN o.status = 'cancelled' THEN NULL
      WHEN o.raw_ship_date IS NOT NULL AND o.order_date IS NOT NULL AND o.raw_ship_date < o.order_date THEN NULL
      ELSE o.raw_ship_date
    END AS ship_date,
    (o.raw_ship_date IS NOT NULL AND o.order_date IS NOT NULL AND o.raw_ship_date < o.order_date) AS ship_date_before_order_flag,
    o.quantity,
    o.negative_quantity_flag,
    (o.quantity > 100) AS quantity_outlier_flag,
    o.parsed_unit_price = 0 AS zero_raw_unit_price_flag,
    CASE
      WHEN o.parsed_unit_price IS NULL OR o.parsed_unit_price <= 0 THEN p.unit_price
      WHEN p.unit_price IS NOT NULL
           AND ABS(o.parsed_unit_price - p.unit_price * 100) < ABS(o.parsed_unit_price - p.unit_price)
        THEN p.unit_price
      ELSE o.parsed_unit_price
    END AS unit_price,
    o.discount,
    o.raw_total_amount,
    o.currency,
    o.status,
    o.payment_method,
    (c.customer_id IS NULL) AS missing_customer_in_dim,
    (p.product_id IS NULL) AS missing_product_in_dim
  FROM orders_dedup AS o
  LEFT JOIN `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers` AS c
    ON o.customer_id = c.customer_id
  LEFT JOIN `project-5e968e62-dcff-4e19-80f.NovaShop_silver.products` AS p
    ON o.product_id = p.product_id
)
SELECT
  * EXCEPT(raw_total_amount),
  ROUND(
    CAST(quantity AS NUMERIC) * CAST(unit_price AS NUMERIC) * CAST(1 - discount AS NUMERIC),
    2
  ) AS calculated_total_amount,
  COALESCE(
    raw_total_amount,
    ROUND(
      CAST(quantity AS NUMERIC) * CAST(unit_price AS NUMERIC) * CAST(1 - discount AS NUMERIC),
      2
    )
  ) AS total_amount,
  CASE
    WHEN raw_total_amount IS NOT NULL
         AND unit_price IS NOT NULL
         AND quantity IS NOT NULL
         AND ABS(
           raw_total_amount - ROUND(
             CAST(quantity AS NUMERIC) * CAST(unit_price AS NUMERIC) * CAST(1 - discount AS NUMERIC),
             2
           )
         ) > 0.05
      THEN TRUE
    ELSE FALSE
  END AS total_amount_mismatch_flag,
  ROUND(
    COALESCE(
      raw_total_amount,
      CAST(quantity AS NUMERIC) * CAST(unit_price AS NUMERIC) * CAST(1 - discount AS NUMERIC)
    ) * CASE WHEN currency = 'EUR' THEN 25 ELSE 1 END,
    2
  ) AS total_amount_czk
FROM base;

CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.rejected_orders` AS
SELECT
  * EXCEPT(
    calculated_total_amount,
    total_amount_mismatch_flag,
    quantity_outlier_flag,
    total_amount_czk,
    missing_customer_in_dim,
    missing_product_in_dim
  ),
  total_amount_mismatch_flag,
  quantity_outlier_flag,
  CASE
    WHEN customer_id = 'C9998' OR product_id = 'P041' OR zero_raw_unit_price_flag OR COALESCE(unit_price, 0) = 0 THEN 'test_order'
    WHEN order_date IS NULL THEN 'invalid_or_missing_order_date'
    WHEN order_date > CURRENT_DATE() THEN 'future_order_date'
    WHEN customer_id IS NULL THEN 'missing_customer_id'
    WHEN missing_customer_in_dim THEN 'unknown_customer_id'
    WHEN product_id IS NULL OR missing_product_in_dim THEN 'unknown_product_id'
    WHEN quantity IS NULL OR quantity <= 0 THEN 'invalid_quantity'
    WHEN unit_price IS NULL OR unit_price <= 0 THEN 'invalid_unit_price'
    ELSE 'other_invalid'
  END AS reject_reason
FROM orders_enriched
WHERE customer_id = 'C9998'
   OR product_id = 'P041'
   OR zero_raw_unit_price_flag
   OR COALESCE(unit_price, 0) = 0
   OR order_date IS NULL
   OR order_date > CURRENT_DATE()
   OR customer_id IS NULL
   OR missing_customer_in_dim
   OR product_id IS NULL
   OR missing_product_in_dim
   OR quantity IS NULL
   OR quantity <= 0
   OR unit_price IS NULL
   OR unit_price <= 0;

CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.orders` AS
SELECT
  * EXCEPT(missing_customer_in_dim, missing_product_in_dim, zero_raw_unit_price_flag)
FROM orders_enriched
WHERE NOT (
  customer_id = 'C9998'
  OR product_id = 'P041'
  OR zero_raw_unit_price_flag
  OR COALESCE(unit_price, 0) = 0
  OR order_date IS NULL
  OR order_date > CURRENT_DATE()
  OR customer_id IS NULL
  OR missing_customer_in_dim
  OR product_id IS NULL
  OR missing_product_in_dim
  OR quantity IS NULL
  OR quantity <= 0
  OR unit_price IS NULL
  OR unit_price <= 0
);