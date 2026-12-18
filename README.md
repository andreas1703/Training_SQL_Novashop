# NovaShop — Bronze-to-Silver ETL & Power BI Analytics

End-to-end data engineering and reporting project for **NovaShop** (Czech Republic e-commerce). I built this pipeline to move raw Bronze tables in Google BigQuery into cleaned Silver dimensions and fact tables, route bad records into audit/quarantine outputs, and connect everything to a multi-page Power BI report.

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
- Deduplicated rows and dropped test account `C9998`.
- Normalized emails (placeholders to `NULL`, lowercase, `email_valid` flag).
- Parsed registration dates across multiple formats (`registration_date_valid`).
- Standardized names (`INITCAP`) and mapped Czech cities to canonical names (`Praha`, `Brno`, `Ostrava`, `Plzeň`, `Olomouc`, `Pardubice`, `Liberec`, `Hradec Králové`, `České Budějovice`, fallback `Unknown`).
- Formatted phone numbers to `+420XXXXXXXXX` or `NULL`, cast `is_vip` to `BOOLEAN`, and merged repeat registrations onto the newest `customer_id`.

### Products (`products.sql`, `Orders.sql`)
- Parsed `CZK`/`Kč` and `EUR`/`€` prices and normalized categories (`Electronics`, `Home`, `Sport`, `Office`, `Garden`, `Other`).
- Moved test rows (`P041`, `%TEST PRODUCT%`) and invalid prices/categories to `products_incorrect`.
- Filled missing/negative prices from order mode prices where available, deduplicated by `product_id`, and converted EUR to CZK (fixed rate `25`).

### Orders (`Orders.sql`)
- Applied explicit and deduplicated `customer_id` mappings, parsed dates, quantities (including `one`–`five`), discount fractions, currencies, statuses, and payment methods.
- Deduplicated `order_id` by status priority (`delivered` > `shipped` > `pending` > `returned` > `cancelled`) and latest dates.
- Added anomaly flags (`negative_quantity_flag`, `quantity_outlier_flag` for `quantity > 100`, `ship_date_before_order_flag`, `total_amount_mismatch_flag`).
- Calculated `calculated_total_amount`, `total_amount`, and `total_amount_czk` (`EUR * 25`), separating invalid/orphan/test rows into `rejected_orders`.

## Semantic Model & DAX

- **Model:** `products` (1) → `orders` (∞) on `product_id`; `customers` linked for customer, city, and VIP slicing.
- **Measures:**
  - `Total Amount CZK = SUM(orders[total_amount_czk])`
  - `Gross Amount CZK = SUMX(orders, orders[quantity] * RELATED(products[unit_price_czk]))`
  - `Net Amount CZK = SUMX(orders, orders[quantity] * RELATED(products[unit_price_czk]) * (1 - COALESCE(orders[discount], 0)))`
  - `Diff total amount and discount = SUM(orders[total_amount_czk]) - [Net Amount CZK]`

## Report Pages & Current Snapshots

- **Sales / Orders:** `2.889K` unique orders, `2.356K` delivered orders, `4.71M` total sales (`total_amount_czk`). Tracks revenue by category (`Electronics` 1.44M, `Home` 1.22M, `Office` 0.88M, `Sport` 0.86M, `Garden` 0.30M), top 5 products (`Office Chair` 0.56M, `27" Monitor` 0.45M, `Vacuum Cleaner` 0.35M, `Smartwatch` 0.30M, `Mechanical Keyboard` 0.28M), city breakdown (`Praha` 1.61M Net Amount CZK), and monthly trend from Jan 2025 to Oct 2026[cite: 5].
- **Customers:** `292` customers with slicers for `city`, `is_vip`, and `registration_date`; VIP share is `41` (`14.04%`) vs `251` (`85.96%`), led by `Praha` (104), `Brno` (41), and `Ostrava` (39), with yearly registrations peaking in 2024 (102)[cite: 6].
- **Products:** `40` SKUs, `1.15K` average `unit_price_czk`, catalog table (`currency`, `category`, `unit_price`), category totals (`Electronics` 13.5K, `Home` 13.1K, `Sport` 8.5K, `Office` 8.1K, `Garden` 2.8K), and top products by `unit_price_czk` (`27" Monitor` 5.0K, `Office Chair` 4.7K, `Vacuum Cleaner` 4.0K, `Smartwatch` 3.2K, `Coffee Maker` 2.5K)[cite: 7].

![Sales Report](graphs/Sales.png)[cite: 5, 8]

## Repository Layout

```text
├── graphs/
│   └── Sales.png             # Sales report snapshot
├── power_bi/
│   └── NovaShop.pbix         # Power BI report
├── sql/
│   ├── customer.sql          # Customer cleaning & audit view
│   ├── products.sql          # Product normalization & quarantine
│   └── Orders.sql            # Combined Bronze-to-Silver pipeline
└── README.md
```[cite: 8]
