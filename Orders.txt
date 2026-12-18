
CREATE TEMP TABLE orders_normalized AS
SELECT DISTINCT
  TRIM(CAST(order_id AS STRING)) AS order_id,
  CASE
    WHEN TRIM(UPPER(CAST(customer_id AS STRING))) = 'C0301' THEN 'C0218'
    WHEN TRIM(UPPER(CAST(customer_id AS STRING))) = 'C0302' THEN 'C0272'
    WHEN TRIM(UPPER(CAST(customer_id AS STRING))) = 'C0303' THEN 'C0202'
    WHEN TRIM(UPPER(CAST(customer_id AS STRING))) = 'C0304' THEN 'C0246'
    WHEN TRIM(UPPER(CAST(customer_id AS STRING))) = 'C0305' THEN 'C0051'
    WHEN TRIM(UPPER(CAST(customer_id AS STRING))) = 'C0306' THEN 'C0232'
    ELSE NULLIF(TRIM(UPPER(CAST(customer_id AS STRING))), '')
  END AS customer_id,
  NULLIF(TRIM(UPPER(CAST(product_id AS STRING))), '') AS product_id,
  COALESCE(
    SAFE.PARSE_DATE('%Y-%m-%d', TRIM(CAST(order_date AS STRING))),
    SAFE.PARSE_DATE('%d.%m.%Y', TRIM(CAST(order_date AS STRING))),
    SAFE.PARSE_DATE('%m/%d/%Y', TRIM(CAST(order_date AS STRING))),
    SAFE.PARSE_DATE('%Y/%m/%d', TRIM(CAST(order_date AS STRING))),
    SAFE.PARSE_DATE('%d %b %Y', TRIM(CAST(order_date AS STRING)))
  ) AS order_date,
  COALESCE(
    SAFE.PARSE_DATE('%Y-%m-%d', TRIM(CAST(ship_date AS STRING))),
    SAFE.PARSE_DATE('%d.%m.%Y', TRIM(CAST(ship_date AS STRING))),
    SAFE.PARSE_DATE('%m/%d/%Y', TRIM(CAST(ship_date AS STRING))),
    SAFE.PARSE_DATE('%Y/%m/%d', TRIM(CAST(ship_date AS STRING))),
    SAFE.PARSE_DATE('%d %b %Y', TRIM(CAST(ship_date AS STRING)))
  ) AS raw_ship_date,
  -- Парсинг quantity: слова, строки с единицами ("1 ks", "3 pcs"), отрицательные через ABS
  ABS(
    SAFE_CAST(
      CASE
        WHEN LOWER(TRIM(CAST(quantity AS STRING))) IN ('one', '1') THEN '1'
        WHEN LOWER(TRIM(CAST(quantity AS STRING))) IN ('two', '2') THEN '2'
        WHEN LOWER(TRIM(CAST(quantity AS STRING))) IN ('three', '3') THEN '3'
        WHEN LOWER(TRIM(CAST(quantity AS STRING))) IN ('four', '4') THEN '4'
        WHEN LOWER(TRIM(CAST(quantity AS STRING))) IN ('five', '5') THEN '5'
        ELSE REGEXP_EXTRACT(TRIM(CAST(quantity AS STRING)), r'-?\d+')
      END AS INT64
    )
  ) AS quantity,
  CAST(unit_price AS STRING) AS raw_unit_price,
  SAFE_CAST(
    REPLACE(
      REGEXP_REPLACE(CAST(unit_price AS STRING), r'[^0-9,.-]', ''),
      ',',
      '.'
    ) AS NUMERIC
  ) AS parsed_unit_price,
  CASE
    WHEN discount IS NULL OR TRIM(CAST(discount AS STRING)) = '' THEN 0.0
    ELSE COALESCE(
      SAFE_CAST(REPLACE(TRIM(CAST(discount AS STRING)), '%', '') AS FLOAT64)
      / CASE
          WHEN SAFE_CAST(REPLACE(TRIM(CAST(discount AS STRING)), '%', '') AS FLOAT64) > 1 THEN 100.0
          ELSE 1.0
        END,
      0.0
    )
  END AS discount,
  SAFE_CAST(
    REPLACE(
      REGEXP_REPLACE(CAST(total_amount AS STRING), r'[^0-9,.-]', ''),
      ',',
      '.'
    ) AS NUMERIC
  ) AS raw_total_amount,
  CASE
    WHEN LOWER(TRIM(CAST(currency AS STRING))) IN ('czk', 'kč') THEN 'CZK'
    WHEN LOWER(TRIM(CAST(currency AS STRING))) IN ('eur', '€') THEN 'EUR'
    ELSE UPPER(TRIM(CAST(currency AS STRING)))
  END AS currency,
  CASE
    WHEN status IS NULL OR TRIM(CAST(status AS STRING)) = '' THEN 'unknown'
    WHEN LOWER(TRIM(CAST(status AS STRING))) IN ('delivered', 'doručeno') THEN 'delivered'
    WHEN LOWER(TRIM(CAST(status AS STRING))) = 'shipped' THEN 'shipped'
    WHEN LOWER(TRIM(CAST(status AS STRING))) IN ('cancelled', 'canceled', 'zrušeno') THEN 'cancelled'
    WHEN LOWER(TRIM(CAST(status AS STRING))) IN ('returned', 'vráceno') THEN 'returned'
    WHEN LOWER(TRIM(CAST(status AS STRING))) IN ('pending', 'new') THEN 'pending'
    ELSE LOWER(TRIM(CAST(status AS STRING)))
  END AS status,
  CASE
    WHEN payment_method IS NULL OR TRIM(CAST(payment_method AS STRING)) = '' THEN 'unknown'
    WHEN LOWER(TRIM(CAST(payment_method AS STRING))) IN ('card', 'credit card', 'karta') THEN 'card'
    WHEN LOWER(TRIM(CAST(payment_method AS STRING))) IN ('cod', 'cash on delivery', 'dobírka') THEN 'cod'
    WHEN LOWER(TRIM(CAST(payment_method AS STRING))) IN ('bank transfer', 'bank_transfer', 'převod') THEN 'bank_transfer'
    WHEN LOWER(TRIM(CAST(payment_method AS STRING))) = 'paypal' THEN 'paypal'
    ELSE LOWER(TRIM(CAST(payment_method AS STRING)))
  END AS payment_method
FROM `project-5e968e62-dcff-4e19-80f.NovaShop.orders`;

CREATE TEMP TABLE orders_dedup AS
SELECT
  * EXCEPT(rn_order)
FROM (
  SELECT
    *,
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
SELECT
  o.order_id,
  o.customer_id,
  o.product_id,
  o.order_date,
  -- Дата отгрузки: NULL для отменённых и при ship_date < order_date
  CASE
    WHEN o.status = 'cancelled' THEN NULL
    WHEN o.raw_ship_date IS NOT NULL AND o.order_date IS NOT NULL AND o.raw_ship_date < o.order_date THEN NULL
    ELSE o.raw_ship_date
  END AS ship_date,
  (o.raw_ship_date IS NOT NULL AND o.order_date IS NOT NULL AND o.raw_ship_date < o.order_date) AS ship_date_before_order_flag,
  o.quantity,
  (o.quantity > 100) AS quantity_outlier_flag,
  -- Цена: из справочника products, если пустая или отличается в ~100 раз
  CASE
    WHEN o.parsed_unit_price IS NULL OR o.parsed_unit_price <= 0 THEN p.unit_price
    WHEN p.unit_price IS NOT NULL
         AND ABS(o.parsed_unit_price - p.unit_price * 100) < ABS(o.parsed_unit_price - p.unit_price)
      THEN p.unit_price
    ELSE o.parsed_unit_price
  END AS unit_price,
  o.discount,
  o.currency,
  -- Пересчёт суммы в валюте заказа и в CZK
  ROUND(
    CAST(o.quantity AS NUMERIC)
    * CASE
        WHEN o.parsed_unit_price IS NULL OR o.parsed_unit_price <= 0 THEN p.unit_price
        WHEN p.unit_price IS NOT NULL
             AND ABS(o.parsed_unit_price - p.unit_price * 100) < ABS(o.parsed_unit_price - p.unit_price)
          THEN p.unit_price
        ELSE o.parsed_unit_price
      END
    * CAST(1 - o.discount AS NUMERIC),
    2
  ) AS calculated_total_amount,
  COALESCE(
    o.raw_total_amount,
    ROUND(
      CAST(o.quantity AS NUMERIC)
      * CASE
          WHEN o.parsed_unit_price IS NULL OR o.parsed_unit_price <= 0 THEN p.unit_price
          WHEN p.unit_price IS NOT NULL
               AND ABS(o.parsed_unit_price - p.unit_price * 100) < ABS(o.parsed_unit_price - p.unit_price)
            THEN p.unit_price
          ELSE o.parsed_unit_price
        END
      * CAST(1 - o.discount AS NUMERIC),
      2
    )
  ) AS total_amount,
  CASE
    WHEN o.raw_total_amount IS NOT NULL
         AND p.unit_price IS NOT NULL
         AND o.quantity IS NOT NULL
         AND ABS(
           o.raw_total_amount - ROUND(
             CAST(o.quantity AS NUMERIC)
             * CASE
                 WHEN o.parsed_unit_price IS NULL OR o.parsed_unit_price <= 0 THEN p.unit_price
                 WHEN p.unit_price IS NOT NULL
                      AND ABS(o.parsed_unit_price - p.unit_price * 100) < ABS(o.parsed_unit_price - p.unit_price)
                   THEN p.unit_price
                 ELSE o.parsed_unit_price
               END
             * CAST(1 - o.discount AS NUMERIC),
             2
           )
         ) > 0.05
      THEN TRUE
    ELSE FALSE
  END AS total_amount_mismatch_flag,
  ROUND(
    COALESCE(
      o.raw_total_amount,
      CAST(o.quantity AS NUMERIC)
      * CASE
          WHEN o.parsed_unit_price IS NULL OR o.parsed_unit_price <= 0 THEN p.unit_price
          WHEN p.unit_price IS NOT NULL
               AND ABS(o.parsed_unit_price - p.unit_price * 100) < ABS(o.parsed_unit_price - p.unit_price)
            THEN p.unit_price
          ELSE o.parsed_unit_price
        END
      * CAST(1 - o.discount AS NUMERIC)
    ) * CASE WHEN o.currency = 'EUR' THEN 25 ELSE 1 END,
    2
  ) AS total_amount_czk,
  o.status,
  o.payment_method,
  (c.customer_id IS NULL) AS missing_customer_in_dim,
  (p.product_id IS NULL) AS missing_product_in_dim
FROM orders_dedup AS o
LEFT JOIN `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers` AS c
  ON o.customer_id = c.customer_id
LEFT JOIN `project-5e968e62-dcff-4e19-80f.NovaShop_silver.products` AS p
  ON o.product_id = p.product_id;

-- Отбракованные заказы (собираются за один проход без перезаписи)
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.orders_incorrect` AS
SELECT
  * EXCEPT(
    ship_date_before_order_flag,
    quantity_outlier_flag,
    calculated_total_amount,
    total_amount_mismatch_flag,
    total_amount_czk,
    missing_customer_in_dim,
    missing_product_in_dim
  ),
  CASE
    WHEN customer_id = 'C9998' OR product_id = 'P041' OR COALESCE(unit_price, 0) = 0 THEN 'test_order'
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

-- Чистая таблица заказов в Silver
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.orders` AS
SELECT
  * EXCEPT(missing_customer_in_dim, missing_product_in_dim)
FROM orders_enriched
WHERE NOT (
  customer_id = 'C9998'
  OR product_id = 'P041'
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