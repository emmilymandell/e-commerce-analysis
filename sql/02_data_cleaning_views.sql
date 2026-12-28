-- ============================================================================
-- 02_data_cleaning_views.sql
-- Purpose: Creating a clean, deduplicated order-grain view (vw_clean_orders)
-- Date window:  2017-01-01 through 2018-08-31 (excludes partial boundary months)
-- ============================================================================

-- Clean Order View (1 row per delivered order, Jan 2017 - Aug 2018)
CREATE OR REPLACE VIEW vw_clean_orders AS
WITH item_totals AS(
    -- Aggregate items by order_id so multi-item orders collapse to one row per order
    SELECT
        order_id,
        COUNT(*) AS item_count,
        COUNT(DISTINCT product_id)AS distinct_products,
        COUNT(DISTINCT seller_id) AS distinct_sellers,
        SUM(price) AS product_revenue,
        SUM(freight_value) AS freight_revenue,
        SUM(price + freight_value) AS gross_order_value
    FROM order_items
    GROUP BY order_id
),
payment_totals AS(
    -- Aggregate payments by order_id so orders with multiple payment rows/installments collapse to one row per order
    SELECT
        order_id,
        COUNT(*) as payment_rows,
        MAX(payment_installments) AS max_installments,
        SUM(payment_value) AS total_payment_value
    FROM order_payments
    GROUP BY order_id
),
review_dedup AS(
    -- Deduplicate reviews to one row per order_id using the most recent review entry
    SELECT DISTINCT ON (order_id)
        order_id,
        review_score,
        review_creation_date,
        review_answer_timestamp
    FROM order_reviews
    ORDER BY
        order_id,
        review_creation_date DESC NULLS LAST,
        review_answer_timestamp DESC NULLS LAST,
        review_id DESC
)
SELECT
    -- Order and customer identifiers / location attributes
    o.order_id,
    c.customer_unique_id,
    c.customer_state,
    c.customer_city,
    c.customer_zip_code_prefix,
    
    -- Order lifecycle timestamps and monthly cohort bucket
    o.order_status,
    o.order_purchase_timestamp,
    DATE_TRUNC('month', o.order_purchase_timestamp)::date AS order_month,
    o.order_approved_at,
    o.order_delivered_carrier_date,
    o.order_delivered_customer_date,
    o.order_estimated_delivery_date,

     -- Delivery timing metrics (in days)    
    ROUND((EXTRACT(EPOCH FROM (o.order_delivered_customer_date - o.order_estimated_delivery_date)) / 86400.0)::numeric, 2) AS days_vs_estimate,
    ROUND((EXTRACT(EPOCH FROM (o.order_delivered_customer_date - o.order_purchase_timestamp)) / 86400.0)::numeric, 2) AS total_delivery_days,
    CASE
        WHEN o.order_delivered_customer_date IS NULL OR o.order_estimated_delivery_date IS NULL THEN NULL
        WHEN o.order_delivered_customer_date <= o.order_estimated_delivery_date THEN TRUE
        ELSE FALSE
    END AS is_on_time,
    
    -- Order financials & item counts
    COALESCE(i.item_count, 0) AS item_count,
    COALESCE(i.distinct_products, 0) AS distinct_products,
    COALESCE(i.distinct_sellers, 0) AS distinct_sellers,
    COALESCE(i.product_revenue, 0.00)::numeric(12, 2) AS product_revenue,
    COALESCE(i.freight_revenue, 0.00)::numeric(12, 2) AS freight_revenue,
    COALESCE(i.gross_order_value, 0.00)::numeric(12, 2) AS gross_order_value,
    COALESCE(p.total_payment_value, 0.00)::numeric(12, 2) AS total_payment_value,
    COALESCE(p.max_installments, 0) AS max_installments,

    -- Review metric
    r.review_score

FROM orders o
JOIN customers c
    ON o.customer_id = c.customer_id
LEFT JOIN item_totals i
    ON o.order_id = i.order_id
LEFT JOIN payment_totals p
    ON o.order_id = p.order_id
LEFT JOIN review_dedup r
    ON o.order_id = r.order_id
WHERE o.order_status = 'delivered'
    AND o.order_purchase_timestamp >= TIMESTAMP '2017-01-01 00:00:00'
    AND o.order_purchase_timestamp < TIMESTAMP '2018-09-01 00:00:00';


-- Reconciliation Check: Confirm vw_clean_orders has 1 row per qualifying delivered order
SELECT
    (SELECT COUNT(*)
    FROM orders
    WHERE order_status = 'delivered'
        AND order_purchase_timestamp >= TIMESTAMP '2017-01-01 00:00:00'
        AND order_purchase_timestamp < TIMESTAMP '2018-09-01 00:00:00') AS expected_delivered_orders,
    (SELECT COUNT(*) FROM vw_clean_orders) AS view_row_count,
    (SELECT COUNT(DISTINCT order_id) FROM vw_clean_orders) AS distinct_order_ids;