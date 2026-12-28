-- ============================================================================
-- 04_delivery_sla_impact.sql
-- Purpose: Evaluate delivery SLA performance, regional bottlenecks across
--          Brazilian states, and the direct impact of late deliveries on
--          customer review scores (Jan 2017 - Aug 2018)
-- Source:  vw_clean_orders (1 row per delivered order, 96,211 rows)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Overall Delivery SLA & Review Score Summary (20-Month Window)
--    Grain: Single platform-wide summary row across valid delivered orders
-- ----------------------------------------------------------------------------
SELECT
    COUNT(*) AS total_delivered_orders,
    COUNT(*) FILTER (WHERE is_on_time IS NOT NULL) AS orders_with_sla_dates,
    COUNT(*) FILTER (WHERE is_on_time = TRUE) AS on_time_orders,
    COUNT(*) FILTER (WHERE is_on_time = FALSE) AS late_orders,
    ROUND(COUNT(*) FILTER (WHERE is_on_time = TRUE) * 100.0 / NULLIF(COUNT(*) FILTER (WHERE is_on_time IS NOT NULL), 0), 2) AS on_time_rate_pct,
    ROUND(AVG(total_delivery_days), 2) AS avg_delivery_days,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY total_delivery_days)::numeric(10,2) AS median_delivery_days,
    ROUND(AVG(days_vs_estimate), 2) AS avg_days_vs_estimate,
    ROUND(AVG(review_score), 2) AS overall_avg_review_score
FROM vw_clean_orders;

-- ----------------------------------------------------------------------------
-- 2. Delivery Lateness Buckets vs. Customer Review Score (SLA Impact Curve)
--    Grain: 1 row per delivery timing tier (ordered chronologically from early to late)
-- ----------------------------------------------------------------------------
WITH order_tiers AS (
    SELECT
        order_id,
        review_score,
        total_delivery_days,
        days_vs_estimate,
        gross_order_value,
        CASE
            WHEN days_vs_estimate IS NULL THEN '0. Missing Dates'
            WHEN days_vs_estimate <= -7 THEN '1. Early (7+ days early)'
            WHEN days_vs_estimate < 0 THEN '2. Early (1-6 days early)'
            WHEN days_vs_estimate = 0 THEN '3. On Estimated Date'
            WHEN days_vs_estimate <= 3 THEN '4. Late (1-3 days late)'
            WHEN days_vs_estimate <= 7 THEN '5. Late (4-7 days late)'
            ELSE '6. Severely Late (8+ days late)'
        END AS delivery_tier,
        CASE
            WHEN days_vs_estimate IS NULL THEN 0
            WHEN days_vs_estimate <= -7 THEN 1
            WHEN days_vs_estimate < 0 THEN 2
            WHEN days_vs_estimate = 0 THEN 3
            WHEN days_vs_estimate <= 3 THEN 4
            WHEN days_vs_estimate <= 7 THEN 5
            ELSE 6
        END AS tier_sort_order
    FROM vw_clean_orders
)
SELECT
    delivery_tier,
    COUNT(*) AS order_count,
    ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER(), 2) AS pct_of_orders,
    ROUND(AVG(total_delivery_days), 2) AS avg_total_delivery_days,
    ROUND(AVG(days_vs_estimate), 2) AS avg_days_vs_estimate,
    COUNT(review_score) AS reviewed_orders,
    ROUND(AVG(review_score), 2) AS avg_review_score,
    ROUND(COUNT(*) FILTER (WHERE review_score <= 2) * 100.0 / NULLIF(COUNT(review_score),0), 2) AS negative_review_pct,
    ROUND(COUNT(*) FILTER (WHERE review_score = 5) * 100.0 / NULLIF(COUNT(review_score), 0), 2) AS five_star_pct
FROM order_tiers
GROUP BY tier_sort_order, delivery_tier
ORDER BY tier_sort_order;

-- ----------------------------------------------------------------------------
-- 3. Monthly Delivery SLA & Customer Satisfaction Trend
--    Grain: 1 row per order_month (tracks operational bottlenecks over time)
-- ----------------------------------------------------------------------------
SELECT
    order_month,
    COUNT(*) AS total_orders,
    ROUND(COUNT(*) FILTER (WHERE is_on_time = TRUE) * 100.0 / NULLIF(COUNT(*) FILTER (WHERE is_on_time IS NOT NULL), 0), 2) AS on_time_rate_pct,
    ROUND(AVG(total_delivery_days), 2) AS avg_delivery_days,
    ROUND(AVG(days_vs_estimate), 2) AS avg_days_vs_estimate,
    ROUND(AVG(review_score), 2) AS avg_review_score,
    ROUND(COUNT(*) FILTER (WHERE review_score <= 2) * 100.0 / NULLIF(COUNT(review_score), 0), 2) AS negative_review_pct
FROM vw_clean_orders
GROUP BY order_month
ORDER BY order_month;

-- ----------------------------------------------------------------------------
-- 4. Regional Logistics & SLA Performance by Customer State
--    Grain: 1 row per customer_state (minimum 100 orders for statistical stability)
-- ----------------------------------------------------------------------------
SELECT
    customer_state,
    COUNT(*) AS total_orders,
    ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER (), 2) AS order_share_pct,
    ROUND(AVG(freight_revenue), 2) AS avg_freight_cost,
    ROUND(AVG(freight_revenue * 100.0 / NULLIF(gross_order_value, 0)), 2) AS avg_freight_to_gmv_pct,
    ROUND(AVG(total_delivery_days), 2) AS avg_delivery_days,
    ROUND(COUNT(*) FILTER (WHERE is_on_time = TRUE) * 100.0 / NULLIF(COUNT(*) FILTER (WHERE is_on_time IS NOT NULL), 0), 2) AS on_time_rate_pct,
    ROUND(AVG(review_score), 2) AS avg_review_score,
    ROUND(COUNT(*) FILTER (WHERE review_score <= 2) * 100.0 / NULLIF(COUNT(review_score),0), 2) AS negative_review_pct
FROM vw_clean_orders
GROUP BY customer_state
HAVING COUNT(*) >= 100
ORDER BY total_orders DESC, customer_state ASC;

-- ----------------------------------------------------------------------------
-- 5. Fulfillment Stage Breakdown (Approval -> Carrier Handoff -> Last-Mile)
--    Grain: 1 row per is_on_time status (isolates where delays actually occur)
-- ----------------------------------------------------------------------------
SELECT
    CASE
        WHEN is_on_time IS TRUE THEN 'On Time'
        WHEN is_on_time IS FALSE THEN 'Late'
        ELSE 'Missing SLA Dates'
    END AS sla_status,
    COUNT(*) AS order_count,
    ROUND(AVG(EXTRACT(EPOCH FROM (order_approved_at - order_purchase_timestamp)) / 86400.0)::numeric, 2) AS avg_approval_days,
    ROUND(AVG(EXTRACT(EPOCH FROM (order_delivered_carrier_date - order_approved_at)) / 86400.0)::numeric, 2) AS avg_seller_handling_days,
    ROUND(AVG(EXTRACT(EPOCH FROM (order_delivered_customer_date - order_delivered_carrier_date)) / 86400.0)::numeric, 2) AS avg_carrier_transit_days,
    ROUND(AVG(total_delivery_days), 2) AS avg_delivery_days,
    ROUND(AVG(review_score), 2) AS avg_review_score
FROM vw_clean_orders
GROUP BY 1
ORDER BY order_count DESC, sla_status ASC;