-- ============================================================================
-- 06_export_tableau_csvs.sql
-- Purpose: Export reconciled CSVs for Tableau Dashboard building
-- ============================================================================

-- 1. Orders Clean (96,211 rows)
\copy (SELECT * FROM vw_clean_orders) TO 'exports/orders_clean.csv' WITH (FORMAT csv, HEADER true)

-- 2. Order Items Clean (109,880 rows)
\copy (
  SELECT
    oi.order_id,
    oi.order_item_id,
    v.order_month,
    v.order_purchase_timestamp,
    v.customer_unique_id,
    v.customer_state,
    v.customer_city,
    v.is_on_time,
    v.days_vs_estimate,
    v.total_delivery_days,
    v.review_score,
    COALESCE(ct.product_category_name_english, p.product_category_name, 'uncategorized') AS category_english,
    oi.price AS item_price,
    oi.freight_value AS item_freight,
    (oi.price + oi.freight_value) AS item_gmv
  FROM order_items oi
  JOIN vw_clean_orders v ON oi.order_id = v.order_id
  LEFT JOIN products p ON oi.product_id = p.product_id
  LEFT JOIN product_category_name_translation ct ON p.product_category_name = ct.product_category_name
) TO 'exports/order_items_clean.csv' WITH (FORMAT csv, HEADER true)

-- 3. Cohort Retention M1-M6 (14 rows)
\copy (
  WITH customer_cohorts AS (
      SELECT customer_unique_id, MIN(order_month) AS cohort_month
      FROM vw_clean_orders
      GROUP BY customer_unique_id
  ),
  cohort_activity AS (
      SELECT
          cc.cohort_month,
          ((EXTRACT(YEAR FROM v.order_month) - EXTRACT(YEAR FROM cc.cohort_month)) * 12
           + (EXTRACT(MONTH FROM v.order_month) - EXTRACT(MONTH FROM cc.cohort_month)))::int AS month_number,
          COUNT(DISTINCT v.customer_unique_id) AS active_customers
      FROM vw_clean_orders v
      JOIN customer_cohorts cc ON v.customer_unique_id = cc.customer_unique_id
      GROUP BY cc.cohort_month, month_number
  ),
  cohort_sizes AS (
      SELECT cohort_month, active_customers AS cohort_size
      FROM cohort_activity
      WHERE month_number = 0
  )
  SELECT
      cs.cohort_month,
      cs.cohort_size,
      ROUND(COALESCE(MAX(ca.active_customers) FILTER (WHERE ca.month_number = 1), 0) * 100.0 / cs.cohort_size, 2) AS m1_retention_pct,
      ROUND(COALESCE(MAX(ca.active_customers) FILTER (WHERE ca.month_number = 2), 0) * 100.0 / cs.cohort_size, 2) AS m2_retention_pct,
      ROUND(COALESCE(MAX(ca.active_customers) FILTER (WHERE ca.month_number = 3), 0) * 100.0 / cs.cohort_size, 2) AS m3_retention_pct,
      ROUND(COALESCE(MAX(ca.active_customers) FILTER (WHERE ca.month_number = 4), 0) * 100.0 / cs.cohort_size, 2) AS m4_retention_pct,
      ROUND(COALESCE(MAX(ca.active_customers) FILTER (WHERE ca.month_number = 5), 0) * 100.0 / cs.cohort_size, 2) AS m5_retention_pct,
      ROUND(COALESCE(MAX(ca.active_customers) FILTER (WHERE ca.month_number = 6), 0) * 100.0 / cs.cohort_size, 2) AS m6_retention_pct
  FROM cohort_sizes cs
  LEFT JOIN cohort_activity ca ON cs.cohort_month = ca.cohort_month
  WHERE cs.cohort_month <= DATE '2018-02-01'
  GROUP BY cs.cohort_month, cs.cohort_size
  ORDER BY cs.cohort_month
) TO 'exports/cohort_retention_m1_m6.csv' WITH (FORMAT csv, HEADER true)