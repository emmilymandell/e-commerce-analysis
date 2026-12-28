## Olist E-Commerce Performance & Logistics Analysis

An end-to-end SQL analytics pipeline and interactive executive dashboard analyzing **96,211 delivered orders** (`$15.37M` GMV) from the Brazilian Olist E-Commerce public dataset (**Jan 1, 2017 – Aug 31, 2018**).

### [View the Interactive Dashboard Live Here on Tableau Public](https://public.tableau.com/views/OlistE-CommercePerformanceLogisticsDashboard/Dashboard1?:language=en-US&publish=yes&:sid=&:redirect=auth&:display_count=n&:origin=viz_share_link)


## Project Overview

High-level e-commerce reporting, such as aggregate revenue totals and raw order counts, often obscures the operational drivers behind customer satisfaction and retention. In marketplace analytics, joining order-level tables directly to item-level tables in a BI tool also introduces fan-out inflation, with double-counting revenue and distorting SLA metrics.

This project develops:

1. **Multi-Grain PostgreSQL Pipeline**: Cleans, reconciles, and exports order-level, item-level, and cohort-level datasets as separate analytical grains to eliminate join fan-out.
2. **Delivery SLA & Customer Satisfaction Analysis**: Buckets delivery variance against estimated dates to quantify the review-score drop-off once orders arrive late.
3. **Interactive Executive Dashboard**: Translates reconciled SQL outputs into a 1-page Tableau Public report with KPI cards, trend analysis, category rankings, state-level cross-filtering, and cohort retention heatmaps.

## Methodology & Pipeline

### 1. Data Processing & Multi-Grain Architecture (`PostgreSQL`)

- **Dataset**: [Brazilian E-Commerce Public Dataset by Olist (Kaggle)](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) spanning **Jan 1, 2017 – Aug 31, 2018** (`96,211` delivered orders, `$15,373,120.01` GMV, `$13,181,027.13` product revenue).
- **Grain Separation**: To prevent fan-out inflation when analyzing order-level and item-level metrics simultaneously, the SQL pipeline exports three distinct CSVs that connect as separate data sources in Tableau Public:
  - `orders_clean.csv` (`96,211` rows): Order-level grain powering headline KPIs, monthly trends, SLA impact, and the Brazil map.
  - `order_items_clean.csv` (`109,880` rows): Item-order grain with English category translations powering the Top 10 Categories breakdown.
  - `cohort_retention_m1_m6.csv` (`14` rows): Pre-aggregated `M1`–`M6` repeat purchase matrix for cohorts from `Jan 2017` through `Feb 2018`.

### 2. Core KPIs & Calculated Fields (`Tableau`)

- **Average Order Value (AOV)**:

```math
\text{AOV} = \frac{\sum \text{Gross Order Value}}{\text{COUNTD}(\text{Order ID})} = \$159.79
```
- **On-Time Delivery Rate**:

```math
\text{On-Time Rate} = \frac{\text{COUNT}(\text{Orders Delivered On or Before Estimate})}{\text{COUNT}(\text{Orders with Valid Delivery Dates})} = 91.87\%
```

- **SLA Buckets (`sla_bucket`)**: Categorizes `days_vs_estimate` into ordered bins ranging from `1. Early (7+ days early)` through `6. Severely Late (8+ days late)` (filtering out the `0. Missing Dates` bucket from the final visual).

### 3. Reconciled Summary Metrics

| Metric | Value | Scope |
| --- | --- | --- |
| **Delivered Orders** | `96,211` | Jan 1, 2017 – Aug 31, 2018 |
| **Gross Merchandise Value (GMV)** | `$15,373,120.01` | Product revenue + freight |
| **Product Revenue (Net)** | `$13,181,027.13` | Excludes freight |
| **Average Order Value (AOV)** | `$159.79` | GMV / distinct delivered orders |
| **On-Time Delivery Rate** | `91.87%` | Delivered on or before estimate |
| **Average Review Score** | `4.16 / 5.0` | Across delivered orders |

### 4. Dashboard Architecture & Visual Diagnostics

[![Olist E-Commerce Performance & Logistics Dashboard](images/dashboard_preview.png)](https://public.tableau.com/...)

- **KPI Banner**: Five headline cards tracking Product Revenue, Delivered Orders, AOV, Review Score, and On-Time Rate.
- **Monthly Product Revenue & Order Volume**: Dual-axis line and bar chart capturing platform growth trends.
- **Top 10 Categories by GMV**: Horizontal bar chart ranked by total item GMV and colored by average review score (`health_beauty`, `watches_gifts`, `bed_bath_table`, etc.).
- **Delivery SLA Impact on Review Scores**: Dual-axis chart grouping orders into SLA buckets (`1. Early (7+ days early)` through `6. Severely Late (8+ days late)`), showing the sharp drop in customer satisfaction once orders arrive late.
- **On-Time Delivery Rate by State**: Interactive filled map of Brazil (all 27 states) configured with **Use as Filter** cross-filtering.
- **Customer Cohort Retention (M1–M6)**: Heatmap tracking repeat purchase rates (`0.09%`–`0.72%`) for cohorts from `Jan 2017` through `Feb 2018` (6-month observability window).

## Tech Stack & Analytical Ecosystem

- **Database & SQL**: PostgreSQL 19 (schema setup, cleaning views via `vw_clean_orders`, reconciliation checks, and reproducible CSV exports)
- **Visualization**: Tableau Public Desktop (macOS)
- **Core Pipeline Scripts**:
  - `sql/01_...sql` – `sql/05_...sql` (Schema creation, data loading, view logic, and metric reconciliation)
  - `sql/06_export_tableau_csvs.sql` (Reproducible export of the three grain-separated CSVs)


## How to Reproduce this Analysis

To clone this repository and reproduce the SQL exports and dashboard locally:

1. Clone the repository:
   ```bash
   git clone [https://github.com/emmilymandell/e-commerce-analysis.git](https://github.com/emmilymandell/e-commerce-analysis.git)

2. Download the raw CSV files from the [Olist Brazilian E-Commerce Dataset on Kaggle](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) and place them in `data/raw/`.
