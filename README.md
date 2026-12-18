# NovaShop — Bronze-to-Silver ETL & Power BI Analytics

End-to-end data engineering and analytics project for **NovaShop** (Czech Republic e-commerce), transforming raw Bronze tables in **Google BigQuery** into clean Silver dimensions, fact tables, quarantine/audit outputs, and a multi-page **Power BI** dashboard.

## Architecture & Data Lineage

- **Source / Bronze layer:** `NovaShop.customers`, `NovaShop.products`, `NovaShop.orders`
- **Target / Silver layer:** `NovaShop_silver.customers`, `NovaShop_silver.products`, `NovaShop_silver.orders`
- **Mapping & Audit artifacts:**
  - `NovaShop_silver.customer_id_map` (repeat customer deduplication mapping)
  - `NovaShop_silver.customers_issues` (view of customer records with quality flags)
  - `NovaShop_silver.products_incorrect` (quarantined product records & error reasons)
  - `NovaShop_silver.rejected_orders` (quarantined orders & `reject_reason`)[cite: 11, 12, 13]

## ETL Pipeline Summary (BigQuery SQL)

### 1. Customers (`customer.sql` & `Orders.sql`)
- Removes exact duplicates and excludes test record `C9998`.
- Normalizes emails (placeholders to `NULL`, lowercase, `email_valid` regex flag).
- Parses multi-format registration dates into `DATE` with `registration_date_valid`.
- Standardizes names (`INITCAP`) and Czech city names (diacritics-insensitive mapping to reference cities such as `Praha`, `Brno`, `Ostrava`, `Plzeň`, `Olomouc`, `Pardubice`, `Liberec`, `Hradec Králové`, `České Budějovice`, fallback `Unknown`).
- Formats phone numbers to `+420XXXXXXXXX` or `NULL`.
- Converts `is_vip` to `BOOLEAN`.
- Maps repeat registrations (same email + name) to the newest `customer_id` via `customer_id_map` and removes mapped duplicates.[cite: 11, 12]

### 2. Products (`products.sql` & `Orders.sql`)
- Parses localized numeric strings (`CZK`/`Kč`, `EUR`/`€`) and normalizes categories (`Electronics`, `Home`, `Sport`, `Office`, `Garden`, `Other`).
- Quarantines test items (`P041`, `%TEST PRODUCT%`) and invalid prices/categories into `products_incorrect`.
- Repairs missing/negative prices using mode prices from `NovaShop.orders` where available, deduplicates by `product_id`, and computes `unit_price_czk` (`EUR * 25`).[cite: 12, 13]

### 3. Orders (`Orders.sql`)
- Maps explicit and deduplicated `customer_id` aliases, normalizes dates, quantities (including words `one`–`five`), discounts (percentages to fractions), currencies, statuses, and payment methods.
- Deduplicates by `order_id` prioritizing `delivered` > `shipped` > `pending` > `returned` > `cancelled` and latest dates.
- Flags anomalies: `negative_quantity_flag`, `quantity_outlier_flag` (`quantity > 100`), `ship_date_before_order_flag`, `total_amount_mismatch_flag`.
- Computes `calculated_total_amount`, `total_amount`, and `total_amount_czk` (`EUR * 25`).
- Splits invalid/test/orphan records into `rejected_orders` and keeps valid rows in `NovaShop_silver.orders`.[cite: 12]

## Power BI Semantic Model & DAX Measures

- **Star schema:** `products` (1) → `orders` (∞) on `product_id`; `customers` linked for customer/city/VIP slices.
- **Core measures:**
  - `Total Amount CZK` = `SUM(orders[total_amount_czk])`
  - `Gross Amount CZK` = `SUMX(orders, orders[quantity] * RELATED(products[unit_price_czk]))`
  - `Net Amount CZK` = `SUMX(orders, orders[quantity] * RELATED(products[unit_price_czk]) * (1 - COALESCE(orders[discount], 0)))`
  - `Diff total amount and discount` = `SUM(orders[total_amount_czk]) - [Net Amount CZK]`

## Dashboard Pages

- **Orders:** order volume trend, payment method & status breakdowns, category/top-5 product/city revenue, `total_amount_czk` vs `Net Amount CZK` comparison.
- **Products:** catalog count, average price in CZK, price sums by category and product.
- **Customer:** customer count, registrations by city and year, VIP vs non-VIP split, invalid/issue views.

## Repository Structure

```text
├── customer.sql          # Customer Bronze -> Silver steps & audit view
├── products.sql          # Standalone product preparation & quarantine script
├── Orders.sql            # Combined Customers, Products, and Orders ETL pipeline
└── README.md
```[cite: 11, 12, 13]
<img width="1408" height="835" alt="image" src="https://github.com/user-attachments/assets/5191ec27-6733-4349-b23f-4bef58304fe0" />

<img width="1332" height="760" alt="image" src="https://github.com/user-attachments/assets/4d0bdabf-846c-4617-a50a-c95390acc8ff" />
