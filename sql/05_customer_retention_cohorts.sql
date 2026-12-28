-- ============================================================================
-- 05_customer_retention_cohorts.sql
-- Purpose: Analyze customer repeat purchase rate, lifetime value (LTV)
--          segmentation, monthly acquisition cohort retention matrix, and
--          whether initial delivery SLA experience impacts repeat ordering
-- Source:  vw_clean_orders (1 row per delivered order, 96,211 rows,
--          93,104 unique customers via customer_unique_id)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. One Time vs. Repeat Customer Summary (Customer Grain)
--    Grain: 1 row per buyer frequency segment (1 order, 2 orders, 3+ orders)
-- ----------------------------------------------------------------------------
WITH customer_summary AS (
    SELECT
        customer_unique_id,
        COUNT(*) AS total_orders,
        SUM(gross_order_value) AS lifetime_gmv,
        SUM(product_revenue) AS lifetime_product_revenue,
        ROUND(AVG(gross_order_value), 2) AS avg_order_value,
        ROUND(AVG(review_score), 2) AS avg_review_score,
        MIN(order_purchase_timestamp) AS first_order_ts,
        MAX(order_purchase_timestamp) AS last_order_ts,
        ROUND((EXTRACT(EPOCH FROM (MAX(order_purchase_timestamp) - MIN(order_purchase_timestamp))) / 86400.0)::numeric, 1) AS customer_lifespan_days
    FROM vw_clean_orders
    GROUP BY customer_unique_id
),
segmented_customers AS (
    SELECT
        CASE
            WHEN total_orders = 1 THEN '1. One Time Buyer (1 order)'
            WHEN total_orders = 2 THEN '2. Repeat Buyer (2 orders)'
            ELSE '3. Loyal Buyer (3+ orders)'
        END AS buyer_segment,
        CASE
            WHEN total_orders = 1 THEN 1
            WHEN total_orders = 2 THEN 2
            ELSE 3
        END AS segment_sort_order,
        total_orders,
        lifetime_gmv,
        avg_order_value,
        avg_review_score,
        customer_lifespan_days
    FROM customer_summary
)
SELECT
    buyer_segment,
    COUNT(*) AS customer_count,
    ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER (), 2) AS pct_of_customers,
    SUM(total_orders) AS total_orders,
    ROUND(SUM(total_orders) * 100.0 / SUM(SUM(total_orders)) OVER (), 2) AS pct_of_orders,
    SUM(lifetime_gmv) AS segment_gmv,
    ROUND(SUM(lifetime_gmv) * 100.0 / SUM(SUM(lifetime_gmv)) OVER (), 2) AS pct_of_gmv,
    ROUND(AVG(lifetime_gmv), 2) AS avg_ltv,
    ROUND(AVG(avg_order_value), 2) AS avg_order_value,
    ROUND(AVG(avg_review_score), 2) AS avg_review_score,
    ROUND(AVG(customer_lifespan_days) FILTER (WHERE total_orders > 1), 1) AS avg_days_between_first_and_last
FROM segmented_customers
GROUP BY buyer_segment, segment_sort_order
ORDER BY segment_sort_order;

-- ----------------------------------------------------------------------------
-- 2. Monthly Acquisition Cohort Retention Table (Months 0 through 6)
--    Grain: 1 row per cohort_month (first purchase month)
-- ----------------------------------------------------------------------------
WITH customer_cohorts AS (
    SELECT
        customer_unique_id,
        MIN(order_month) AS cohort_month
    FROM vw_clean_orders
    GROUP BY customer_unique_id
),
cohort_activity AS (
    SELECT
        cc.cohort_month,
        ((EXTRACT(YEAR FROM v.order_month) - EXTRACT(YEAR FROM cc.cohort_month)) * 12 + (EXTRACT(MONTH FROM v.order_month) - EXTRACT(MONTH FROM cc.cohort_month)))::int AS month_number,
        COUNT(DISTINCT v.customer_unique_id) AS active_customers
    FROM vw_clean_orders v
    JOIN customer_cohorts cc
        ON v.customer_unique_id = cc.customer_unique_id
    GROUP BY cc.cohort_month, month_number
),
cohort_sizes AS (
    SELECT
        cohort_month,
        active_customers AS cohort_size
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
LEFT JOIN cohort_activity ca
    ON cs.cohort_month = ca.cohort_month
WHERE cs.cohort_month <= DATE '2018-02-01'
GROUP BY cs.cohort_month, cs.cohort_size
ORDER BY cs.cohort_month;

-- ----------------------------------------------------------------------------
-- 3. Time-to-Second-Order Distribution (For Repeat Buyers)
--    Grain: 1 row per inter-purchase timing bucket
-- ----------------------------------------------------------------------------
WITH ranked_orders AS (
    SELECT
        customer_unique_id,
        order_purchase_timestamp,
        ROW_NUMBER() OVER (PARTITION BY customer_unique_id ORDER BY order_purchase_timestamp ASC, order_id ASC) AS order_seq
    FROM vw_clean_orders
),
first_two_orders AS (
    SELECT
        o1.customer_unique_id,
        ROUND((EXTRACT(EPOCH FROM (o2.order_purchase_timestamp - o1.order_purchase_timestamp)) / 86400.0)::numeric, 2) AS days_to_second_order
    FROM ranked_orders o1
    JOIN ranked_orders o2
        ON o1.customer_unique_id = o2.customer_unique_id
        AND o1.order_seq = 1
        AND o2.order_seq = 2
),
timing_buckets AS (
    SELECT
        CASE
            WHEN days_to_second_order < 1 THEN '1. Same Day (< 24 hrs)'
            WHEN days_to_second_order <= 7 THEN '2. Within 1 Week (1-7 days)'
            WHEN days_to_second_order <= 30 THEN '3. Within 1 Month (8-30 days)'
            WHEN days_to_second_order <= 90 THEN '4. 1 to 3 Months (31-90 days)'
            WHEN days_to_second_order <= 180 THEN '5. 3 to 6 Months (91-180 days)'
            ELSE '6. Over 6 Months (181+ days)'
        END AS repurchase_window,
        CASE
            WHEN days_to_second_order < 1 THEN 1
            WHEN days_to_second_order <= 7 THEN 2
            WHEN days_to_second_order <= 30 THEN 3
            WHEN days_to_second_order <= 90 THEN 4
            WHEN days_to_second_order <= 180 THEN 5
            ELSE 6
        END AS bucket_sort_order,
        days_to_second_order
    FROM first_two_orders
)
SELECT
    repurchase_window,
    COUNT(*) AS repeat_customers,
    ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER(), 2) AS pct_of_repeat_buyers,
    ROUND(AVG(days_to_second_order), 1) AS avg_days_to_second_order,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY days_to_second_order)::numeric(10, 1) AS median_days_to_second_order
FROM timing_buckets
GROUP BY repurchase_window, bucket_sort_order
ORDER BY bucket_sort_order;

-- ----------------------------------------------------------------------------
-- 4. First-Order Delivery SLA Experience vs. Repeat Purchase Rate
--    Grain: 1 row per first-order SLA outcome (On Time vs. Late)
-- ----------------------------------------------------------------------------
WITH first_orders AS (
    SELECT DISTINCT ON (customer_unique_id)
        customer_unique_id,
        is_on_time AS first_order_on_time,
        review_score AS first_order_review_score
    FROM vw_clean_orders
    WHERE is_on_time IS NOT NULL
    ORDER BY customer_unique_id, order_purchase_timestamp ASC, order_id ASC
),
customer_order_counts AS (
    SELECT
        customer_unique_id,
        COUNT(*) AS total_orders
    FROM vw_clean_orders
    GROUP BY customer_unique_id
)
SELECT
    CASE
        WHEN fo.first_order_on_time IS TRUE THEN '1. First Order On Time'
        ELSE '2. First Order Late'
    END AS first_order_sla_outcome,
    COUNT(*) AS customers,
    COUNT(*) FILTER (WHERE coc.total_orders > 1) AS repeat_customers,
    ROUND(COUNT(*) FILTER (WHERE coc.total_orders > 1) * 100.0 / NULLIF(COUNT(*), 0), 2) AS repeat_purchase_rate_pct,
    ROUND(AVG(fo.first_order_review_score), 2) AS avg_first_order_review
FROM first_orders fo
JOIN customer_order_counts coc
    ON fo.customer_unique_id = coc.customer_unique_id
GROUP BY 1
ORDER BY 1;