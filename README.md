# NovaShop — Bronze-to-Silver ETL & Power BI Analytics

End-to-end data engineering and reporting project for **NovaShop** (Czech Republic e-commerce). Raw Bronze tables in **Google BigQuery** are cleaned into Silver dimensions and fact tables, routed into audit/quarantine outputs, and connected to a multi-page **Power BI** report.

## Architecture & Data Lineage

- **Bronze:** `NovaShop.customers`, `NovaShop.products`, `NovaShop.orders`
- **Silver:** `NovaShop_silver.customers`, `NovaShop_silver.products`, `NovaShop_silver.orders`
- **Audit & Mapping:**
  - `NovaShop_silver.customer_id_map` — repeat customer ID mapping
  - `NovaShop_silver.customers_issues` — view of customer rows failing quality checks
  - `NovaShop_silver.products_incorrect` — quarantined catalog rows and error reasons
  - `NovaShop_silver.rejected_orders` — rejected orders and `reject_reason`

## SQL ETL Pipeline (BigQuery)

### Customers (`customer.sql`, `Orders.sql`)
- Deduplicates rows and drops test account `C9998`.
- Normalizes emails (placeholders to `NULL`, lowercase, `email_valid` flag).
- Parses registration dates across multiple formats (`registration_date_valid`).
- Standardizes names (`INITCAP`) and maps Czech cities to canonical names (`Praha`, `Brno`, `Ostrava`, `Plzeň`, `Olomouc`, `Pardubice`, `Liberec`, `Hradec Králové`, `České Budějovice`, fallback `Unknown`).
- Formats phone numbers to `+420XXXXXXXXX` or `NULL`, casts `is_vip` to `BOOLEAN`, and merges repeat registrations onto the newest `customer_id`.

### Products (`products.sql`, `Orders.sql`)
- Parses `CZK`/`Kč` and `EUR`/`€` prices and normalizes categories (`Electronics`, `Home`, `Sport`, `Office`, `Garden`, `Other`).
- Moves test rows (`P041`, `%TEST PRODUCT%`) and invalid prices/categories to `products_incorrect`.
- Fills missing/negative prices from order mode prices where available, deduplicates by `product_id`, and converts EUR to CZK (`* 25`).

### Orders (`Orders.sql`)
- Applies explicit and deduplicated `customer_id` mappings, parses dates, quantities (including `one`–`five`), discount fractions, currencies, statuses, and payment methods.
- Deduplicates `order_id` by status priority (`delivered` > `shipped` > `pending` > `returned` > `cancelled`) and latest dates.
- Adds anomaly flags (`negative_quantity_flag`, `quantity_outlier_flag` for `quantity > 100`, `ship_date_before_order_flag`, `total_amount_mismatch_flag`).
- Calculates `calculated_total_amount`, `total_amount`, and `total_amount_czk` (`EUR * 25`), separating invalid/orphan/test rows into `rejected_orders`.

## Semantic Model & DAX

- **Model:** `products` (1) → `orders` (∞) on `product_id`; `customers` linked for customer, city, and VIP slicing.
- **Measures:**
  - `Total Amount CZK` = `SUM(orders[total_amount_czk])`
  - `Gross Amount CZK` = `SUMX(orders, orders[quantity] * RELATED(products[unit_price_czk]))`
  - `Net Amount CZK` = `SUMX(orders, orders[quantity] * RELATED(products[unit_price_czk]) * (1 - COALESCE(orders[discount], 0)))`
  - `Diff total amount and discount` = `SUM(orders[total_amount_czk]) - [Net Amount CZK]`

## Report Pages

- **Orders:** order volume trend, payment method and status breakdowns, revenue by category/city/top-5 products, and `total_amount_czk` vs. `Net Amount CZK`.
- **Products:** SKU count, average CZK price, and price totals by category and product.
- **Customer:** customer count, registrations by city and year, VIP share, and issue views.

## Repository Layout

```text
├── customer.sql          # Customer cleaning & audit view
├── products.sql          # Product normalization & quarantine
├── Orders.sql            # Combined Bronze-to-Silver pipeline
├── NovaShop.pbix         # Power BI report
└── README.md
