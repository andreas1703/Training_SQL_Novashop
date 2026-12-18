-- STEP 1: Load from raw, remove full duplicates and the test customer
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
AS
SELECT DISTINCT *
FROM `project-5e968e62-dcff-4e19-80f.NovaShop.customers`
WHERE customer_id != 'C9998';

-- STEP 2: Email: placeholders -> NULL, lowercase, validity flag
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
AS
WITH
  e AS (
    SELECT
      * EXCEPT (email),
      CASE
        WHEN email IS NULL THEN NULL
        WHEN TRIM(email) IN ('', '-') THEN NULL
        WHEN LOWER(TRIM(email)) IN ('n/a', 'null') THEN NULL
        ELSE LOWER(TRIM(email))
        END
        AS email_clean
    FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
  )
SELECT
  * EXCEPT (email_clean),
  IF(
    REGEXP_CONTAINS(email_clean, r'^[^@\s]+@[^@\s]+\.[a-z]{2,}$'),
    email_clean,
    NULL)
    AS email,
  COALESCE(REGEXP_CONTAINS(email_clean, r'^[^@\s]+@[^@\s]+\.[a-z]{2,}$'), FALSE)
    AS email_valid
FROM e;

-- STEP 3: Registration date: 4 formats, invalid -> NULL + flag
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
AS
WITH
  d AS (
    SELECT
      *,
      COALESCE(
        SAFE.PARSE_DATE('%Y-%m-%d', TRIM(registration_date)),
        SAFE.PARSE_DATE('%d.%m.%Y', TRIM(registration_date)),
        SAFE.PARSE_DATE('%m/%d/%Y', TRIM(registration_date)),
        SAFE.PARSE_DATE('%d %b %Y', TRIM(registration_date)))
        AS reg_date
    FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
  )
SELECT
  * EXCEPT (registration_date, reg_date),
  IF(reg_date BETWEEN DATE '2000-01-01' AND DATE '2026-10-31', reg_date, NULL)
    AS registration_date,
  COALESCE(reg_date BETWEEN DATE '2000-01-01' AND DATE '2026-10-31', FALSE)
    AS registration_date_valid
FROM d;

-- STEP 4: Names -> proper case, city -> reference list
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
AS
WITH
  k AS (
    SELECT
      *,
      LOWER(REGEXP_REPLACE(NORMALIZE(TRIM(city), NFD), r'\pM', '')) AS city_key
    FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
  )
SELECT
  * EXCEPT (first_name, last_name, city, city_key),
  NULLIF(INITCAP(TRIM(first_name)), '') AS first_name,
  NULLIF(INITCAP(TRIM(last_name)), '') AS last_name,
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
    ELSE INITCAP(TRIM(city))
    END
    AS city
FROM k;

-- STEP 5: Phone -> +420XXXXXXXXX, anything else -> NULL
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
AS
WITH
  p AS (
    SELECT *, REGEXP_REPLACE(phone, r'\D', '') AS phone_digits
    FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
  )
SELECT
  * EXCEPT (phone, phone_digits),
  CASE
    WHEN LENGTH(phone_digits) = 9 THEN CONCAT('+420', phone_digits)
    WHEN LENGTH(phone_digits) = 12 AND STARTS_WITH(phone_digits, '420')
      THEN CONCAT('+', phone_digits)
    WHEN LENGTH(phone_digits) = 14 AND STARTS_WITH(phone_digits, '00420')
      THEN CONCAT('+', SUBSTR(phone_digits, 3))
    ELSE NULL
    END
    AS phone
FROM p;

-- STEP 6: is_vip -> BOOL (empty = not VIP)
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
AS
SELECT
  * EXCEPT (is_vip),
  -- [18.12.2026 13:33] Anastes:
  COALESCE(LOWER(TRIM(is_vip)) IN ('1', 'true', 'y', 'yes'), FALSE) AS is_vip
FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`;

-- STEP 7: Repeat registrations: same email + same name = one customer.
-- Keep the newest record (latest registration_date); map the other ids to it.
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customer_id_map`
AS
WITH
  g AS (
    SELECT
      customer_id,
      FIRST_VALUE(customer_id)
        OVER (
          PARTITION BY email, LOWER(first_name), LOWER(last_name)
          ORDER BY registration_date DESC NULLS LAST, customer_id DESC
        )
        AS keep_id
    FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
    WHERE email IS NOT NULL
  )
SELECT customer_id AS old_id, keep_id AS new_id
FROM g
WHERE customer_id != keep_id;

-- STEP 8: Drop the mapped duplicates
CREATE OR REPLACE TABLE `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
AS
SELECT c.*
FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers` AS c
LEFT JOIN `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customer_id_map` AS m
  ON c.customer_id = m.old_id
WHERE m.old_id IS NULL;

-- STEP 9: Customers with data quality issues (nothing is deleted)
CREATE OR REPLACE VIEW `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers_issues`
AS
SELECT *
FROM `project-5e968e62-dcff-4e19-80f.NovaShop_silver.customers`
WHERE
  NOT email_valid
  OR NOT registration_date_valid
  OR phone IS NULL
  OR city = 'Unknown';

