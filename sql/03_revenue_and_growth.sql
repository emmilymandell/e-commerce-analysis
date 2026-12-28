-- ============================================================================
-- 03_revenue_and_growth.sql
-- Purpose: Analyze monthly GMV, order volume, AOV, MoM growth, payment mix,
--          and top product categories across delivered orders (Jan 2017 - Aug 2018)
-- Source: vw_clean_orders (order grain) + order_items/products (item grain)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Monthly Revenue, Order Volume, AOV & Month-over-Month (MoM) Growth
--    Grain: 1 row per order_month (20 full months)
-- ----------------------------------------------------------------------------
WITH monthly_metrics AS (
    SELECT
        order_month,
        COUNT(*) AS total_orders,
        COUNT(DISTINCT customer_unique_id) AS unique_customers,
        SUM(item_count) AS total_items_sold,
        SUM(product_revenue) AS product_revenue,
        SUM(freight_revenue) AS freight_revenue,
        SUM(gross_order_value) AS gross_merchandise_value,
        ROUND(AVG(gross_order_value), 2) AS avg_order_value,
        ROUND(AVG(item_count), 2) AS avg_items_per_order,
        ROUND(SUM(freight_revenue) * 100.0 / NULLIF(SUM(gross_order_value), 0), 2) AS freight_share_pct
    FROM vw_clean_orders
    GROUP BY order_month
),
monthly_with_lag AS (
    SELECT
        *,
        LAG(gross_merchandise_value) OVER (ORDER BY order_month) AS prev_gmv,
        LAG(total_orders) OVER (ORDER BY order_month) AS prev_orders
    FROM monthly_metrics
)
SELECT
    order_month,
    total_orders,
    unique_customers,
    total_items_sold,
    product_revenue,
    freight_revenue,
    gross_merchandise_value,
    avg_order_value,
    avg_items_per_order,
    freight_share_pct,
    ROUND((gross_merchandise_value - prev_gmv) * 100.0 / NULLIF(prev_gmv, 0), 2) AS mom_gmv_growth_pct,
    ROUND((total_orders - prev_orders) * 100.0 / NULLIF(prev_orders, 0), 2) AS mom_orders_growth_pct
FROM monthly_with_lag
ORDER BY order_month;

-- ----------------------------------------------------------------------------
-- 2. Overall Revenue & AOV Summary KPIs (20-Month Window)
--    Grain: 1 summary row across all qualifying delivered orders
-- ----------------------------------------------------------------------------
SELECT
    COUNT(*) AS total_delivered_orders,
    COUNT(DISTINCT customer_unique_id) AS total_unique_customers,
    SUM(product_revenue) AS total_product_revenue,
    SUM(freight_revenue) AS total_freight_revenue,
    SUM(gross_order_value) AS total_gmv,
    ROUND(AVG(gross_order_value), 2) AS overall_aov,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY gross_order_value)::numeric(10, 2) AS median_order_value,
    ROUND(AVG(max_installments), 2) as avg_max_installments
FROM vw_clean_orders;

-- ----------------------------------------------------------------------------
-- 3. Top 15 Product Categories by Revenue (with English Translation)
--    Grain: Item-level filtered to clean delivered orders via INNER JOIN
-- ----------------------------------------------------------------------------
WITH category_sales AS (
    SELECT
        COALESCE(ct.product_category_name_english, p.product_category_name, 'uncategorized') AS category_english,
        COUNT(DISTINCT oi.order_id) AS orders_with_category,
        COUNT(*) AS units_sold,
        SUM(oi.price) AS category_product_revenue,
        SUM(oi.freight_value) AS category_freight_revenue,
        SUM(oi.price + oi.freight_value) AS category_gmv,
        ROUND(AVG(oi.price), 2) AS avg_item_price
    FROM order_items AS oi
    INNER JOIN vw_clean_orders AS v
        ON oi.order_id = v.order_id
    LEFT JOIN products AS p
        ON oi.product_id = p.product_id
    LEFT JOIN product_category_name_translation AS ct
        ON p.product_category_name = ct.product_category_name
    GROUP BY 1
)
SELECT
    category_english,
    orders_with_category,
    units_sold,
    category_product_revenue,
    category_freight_revenue,
    category_gmv,
    avg_item_price,
    ROUND(category_gmv * 100.0 / SUM(category_gmv) OVER (), 2) AS pct_of_total_gmv,
    ROUND(SUM(category_gmv) OVER (ORDER BY category_gmv DESC) * 100.0 / SUM(category_gmv) OVER (), 2) AS cumulative_gmv_pct
FROM category_sales
ORDER BY category_gmv DESC
LIMIT 15;

-- ----------------------------------------------------------------------------
-- 4. Payment Method & Installment Breakdown (Filtered to Clean Orders)
--    Grain: Payment-row grain joined to vw_clean_orders
-- ----------------------------------------------------------------------------
SELECT
    op.payment_type,
    COUNT(DISTINCT op.order_id) AS orders_using_method,
    COUNT(*) AS payment_transactions,
    SUM(op.payment_value) AS total_payment_value,
    ROUND(SUM(op.payment_value) * 100.0 / SUM(SUM(op.payment_value)) OVER(), 2) AS payment_share_pct,
    ROUND(AVG(op.payment_installments), 2) AS avg_installments,
    ROUND(AVG(op.payment_value), 2) AS avg_payment_value
FROM order_payments AS op
JOIN vw_clean_orders AS v
    ON op.order_id = v.order_id
GROUP BY op.payment_type
ORDER BY total_payment_value DESC;