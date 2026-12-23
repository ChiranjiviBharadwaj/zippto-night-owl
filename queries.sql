-- Zippto Night Owl (v1.1) — Complete Cleaning Pipeline & 12 Business Questions
-- Compatible with PostgreSQL / DuckDB / SQLite (standard CTE syntax).
-- Note: For UTC->IST conversion, adjust the timestamp function to your SQL dialect.
-- All dates & hour bands are evaluated in IST (+05:30).
-- Launch cutoff: 2026-09-28 00:00:00 IST (Week 9 of 16; 56 nights through 2026-11-22)
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 0. CLEANING PIPELINE (M1)
-- Raw rows: 340,249 | UTC rows (legacy_pos): 102,224 | Duplicate order_ids: 3,702
-- Non-canonical city spellings: 102,359 | Test orders (post-dedup): 900
-- Cleaned delivered orders (all 16 weeks): 316,981 | Refunds: 10,005 | Cancelled: 8,661
-- ----------------------------------------------------------------------------
WITH standardized AS (
    SELECT
        order_id,
        customer_id,
        store_id,
        rider_id,
        CASE LOWER(TRIM(city))
            WHEN 'bengaluru' THEN 'Bengaluru'
            WHEN 'bangalore' THEN 'Bengaluru'
            WHEN 'blr'       THEN 'Bengaluru'
            WHEN 'mumbai'    THEN 'Mumbai'
            WHEN 'bombay'    THEN 'Mumbai'
            WHEN 'gurugram'  THEN 'Gurugram'
            WHEN 'gurgaon'   THEN 'Gurugram'
            WHEN 'hyderabad' THEN 'Hyderabad'
            WHEN 'hyd'       THEN 'Hyderabad'
            ELSE city
        END AS city_clean,
        CASE
            -- legacy_pos rows are stamped in UTC (ISO-8601 ending in 'Z'); convert to IST (+05:30)
            WHEN source_system = 'legacy_pos'
                THEN datetime(REPLACE(REPLACE(created_at, 'T', ' '), 'Z', ''), '+330 minutes')
            ELSE datetime(created_at)
        END AS ts_ist,
        source_system,
        status,
        gmv,
        discount,
        delivery_fee,
        promo_code,
        promised_minutes,
        delivered_minutes,
        is_test,
        ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY created_at) AS rn
    FROM orders_raw
),
dedup_non_test AS (
    SELECT *
    FROM standardized
    WHERE rn = 1
      AND is_test = FALSE
),
refunds_agg AS (
    -- Refund rows have order_id = '<parent_order_id>-R' and negative gmv (always +6 hrs after parent)
    SELECT
        REPLACE(order_id, '-R', '') AS parent_order_id,
        ABS(SUM(gmv))               AS refund_gmv
    FROM dedup_non_test
    WHERE status = 'REFUNDED'
    GROUP BY REPLACE(order_id, '-R', '')
),
clean_delivered AS (
    SELECT
        d.order_id,
        d.customer_id,
        d.store_id,
        d.rider_id,
        d.city_clean,
        d.ts_ist,
        CAST(strftime('%H', d.ts_ist) AS INTEGER) AS hour_ist,
        date(d.ts_ist)                            AS order_date_ist,
        CASE
            WHEN CAST(strftime('%H', d.ts_ist) AS INTEGER) BETWEEN 0 AND 3 THEN 'Night'
            ELSE 'Day'
        END AS day_part,
        CASE WHEN d.ts_ist >= '2026-09-28 00:00:00' THEN 1 ELSE 0 END AS since_launch,
        d.gmv,
        COALESCE(r.refund_gmv, 0.0)               AS refund_gmv,
        d.gmv - COALESCE(r.refund_gmv, 0.0)       AS net_gmv,
        d.discount,
        d.delivery_fee,
        d.promo_code,
        d.promised_minutes,
        d.delivered_minutes,
        CASE WHEN d.delivered_minutes <= d.promised_minutes THEN 1 ELSE 0 END AS is_on_time,
        0.22 * (d.gmv - d.discount) + d.delivery_fee AS net_revenue,
        c.rider_cost_per_order,
        7.0 AS packaging_cost
    FROM dedup_non_test d
    LEFT JOIN refunds_agg r
        ON d.order_id = r.parent_order_id
    LEFT JOIN cost_rider_by_hour c
        ON CAST(strftime('%H', d.ts_ist) AS INTEGER) = c.hour
    WHERE d.status = 'DELIVERED'
)

-- ============================================================================
-- THE 12 BUSINESS QUESTIONS (M3)
-- ============================================================================

-- Q1: How many delivered orders are there after cleaning (all 16 weeks)?
-- Expected: 316,981
SELECT COUNT(*) AS q1_delivered_orders_all_16w
FROM clean_delivered;

-- Q2: Net GMV (GMV minus refunds) by city since launch, ranked.
-- Expected: 1. Bengaluru ₹32,123,771.74 | 2. Mumbai ₹29,164,027.49
--           3. Gurugram  ₹17,017,372.66 | 4. Hyderabad ₹16,815,852.52
SELECT
    city_clean,
    COUNT(*)                AS orders,
    ROUND(SUM(gmv), 2)      AS gross_gmv,
    ROUND(SUM(refund_gmv), 2) AS refunded_gmv,
    ROUND(SUM(net_gmv), 2)  AS net_gmv,
    RANK() OVER (ORDER BY SUM(net_gmv) DESC) AS gmv_rank
FROM clean_delivered
WHERE since_launch = 1
GROUP BY city_clean
ORDER BY net_gmv DESC;

-- Q3: Share of orders since launch that are night orders (%).
-- Expected: 16.89% (29,343 of 173,726)
SELECT
    SUM(CASE WHEN day_part = 'Night' THEN 1 ELSE 0 END) AS night_orders,
    COUNT(*)                                            AS total_orders,
    ROUND(100.0 * SUM(CASE WHEN day_part = 'Night' THEN 1 ELSE 0 END) / COUNT(*), 2) AS night_share_pct
FROM clean_delivered
WHERE since_launch = 1;

-- Q4: Average order value (GMV) of night and day orders since launch.
-- Expected: Night ₹475.08 | Day ₹575.30
SELECT
    day_part,
    COUNT(*)            AS orders,
    ROUND(AVG(gmv), 2)  AS avg_order_value_gmv
FROM clean_delivered
WHERE since_launch = 1
GROUP BY day_part;

-- Q5: On-time % (delivered within promised minutes) for night and day orders since launch.
-- Expected: Night 80.31% | Day 66.58%
SELECT
    day_part,
    ROUND(100.0 * AVG(is_on_time), 2) AS on_time_pct
FROM clean_delivered
WHERE since_launch = 1
GROUP BY day_part;

-- Q6: Contribution margin per order for night and day orders since launch
--     (net revenue after discounts, minus rider, packaging, and night store cost incl. 0-order store-nights).
--     Night-enabled stores = 16; Launch nights = 56 (2026-09-28 to 2026-11-22); Store cost = ₹2,300/store-night.
-- Expected: Night -₹21.52 | Day +₹97.17
WITH store_night_cost AS (
    SELECT COUNT(*) * 56 * 2300.0 AS total_night_store_cost
    FROM stores
    WHERE night_enabled = TRUE
)
SELECT
    c.day_part,
    COUNT(*) AS orders,
    ROUND(AVG(c.net_revenue - c.rider_cost_per_order - c.packaging_cost), 2) AS cm1_pre_store_per_order,
    ROUND(
        (SUM(c.net_revenue - c.rider_cost_per_order - c.packaging_cost)
         - CASE WHEN c.day_part = 'Night' THEN MAX(s.total_night_store_cost) ELSE 0.0 END)
        / COUNT(*),
        2
    ) AS cm2_per_order
FROM clean_delivered c
CROSS JOIN store_night_cost s
WHERE c.since_launch = 1
GROUP BY c.day_part;

-- Q7: Which city has the most negative contribution margin per night order?
-- Expected: Hyderabad (-₹52.14/order), ahead of Gurugram (-₹50.65), Mumbai (-₹9.41), Bengaluru (-₹1.77).
WITH city_night_cost AS (
    SELECT city, COUNT(*) * 56 * 2300.0 AS city_store_cost
    FROM stores
    WHERE night_enabled = TRUE
    GROUP BY city
)
SELECT
    c.city_clean,
    COUNT(*) AS night_orders,
    ROUND(SUM(c.net_revenue - c.rider_cost_per_order - c.packaging_cost), 2) AS total_cm1,
    ROUND(sc.city_store_cost, 2) AS city_store_cost,
    ROUND(SUM(c.net_revenue - c.rider_cost_per_order - c.packaging_cost) - sc.city_store_cost, 2) AS total_cm2,
    ROUND((SUM(c.net_revenue - c.rider_cost_per_order - c.packaging_cost) - sc.city_store_cost) / COUNT(*), 2) AS cm2_per_night_order
FROM clean_delivered c
JOIN city_night_cost sc ON c.city_clean = sc.city
WHERE c.since_launch = 1
  AND c.day_part = 'Night'
GROUP BY c.city_clean, sc.city_store_cost
ORDER BY cm2_per_night_order ASC;

-- Q8: Night repeat rate: % of night customers since launch with 2+ night orders.
-- Expected: 85.72% (7,687 of 8,968 customers)
WITH cust_night AS (
    SELECT customer_id, COUNT(*) AS n_orders
    FROM clean_delivered
    WHERE since_launch = 1
      AND day_part = 'Night'
    GROUP BY customer_id
)
SELECT
    COUNT(*)                                                AS night_customers,
    SUM(CASE WHEN n_orders >= 2 THEN 1 ELSE 0 END)          AS repeat_customers,
    ROUND(100.0 * SUM(CASE WHEN n_orders >= 2 THEN 1 ELSE 0 END) / COUNT(*), 2) AS night_repeat_rate_pct
FROM cust_night;

-- Q9: Refund rate (refunded GMV as % of GMV) for night and day orders since launch.
-- Expected: Night 2.72% | Day 1.81%
SELECT
    day_part,
    ROUND(SUM(refund_gmv), 2) AS refunded_gmv,
    ROUND(SUM(gmv), 2)        AS gross_gmv,
    ROUND(100.0 * SUM(refund_gmv) / SUM(gmv), 2) AS refund_rate_pct
FROM clean_delivered
WHERE since_launch = 1
GROUP BY day_part;

-- Q10: How many duplicate order rows did you remove?
-- Expected: 3,702 (dedup by order_id across raw rows; 3,685 if test orders removed first; 1,133 exact all-col duplicates)
SELECT COUNT(*) - COUNT(DISTINCT order_id) AS q10_duplicate_order_rows_removed
FROM orders_raw;

-- Q11: How many raw rows have timestamps stamped in UTC?
-- Expected: 102,224 (100% of source_system = 'legacy_pos', also ending in 'Z')
SELECT COUNT(*) AS q11_raw_utc_rows
FROM orders_raw
WHERE source_system = 'legacy_pos';

-- Q12: Experiment — night orders per assigned user in free_delivery vs control since launch, and % lift.
-- Expected: free_delivery = 0.7467 (15,754 / 21,098) | control = 0.6501 (13,589 / 20,902) | Lift = +14.85%
WITH user_night AS (
    SELECT
        e.experiment_group,
        e.customer_id,
        COUNT(c.order_id) AS night_orders
    FROM experiment_assignment e
    LEFT JOIN clean_delivered c
        ON e.customer_id = c.customer_id
       AND c.since_launch = 1
       AND c.day_part = 'Night'
    GROUP BY e.experiment_group, e.customer_id
),
grp AS (
    SELECT
        experiment_group,
        COUNT(*)                         AS assigned_users,
        SUM(night_orders)                AS total_night_orders,
        1.0 * SUM(night_orders) / COUNT(*) AS night_orders_per_user
    FROM user_night
    GROUP BY experiment_group
)
SELECT
    experiment_group,
    assigned_users,
    total_night_orders,
    ROUND(night_orders_per_user, 4) AS night_orders_per_user,
    ROUND(
        100.0 * (
            (SELECT night_orders_per_user FROM grp WHERE experiment_group = 'free_delivery')
            / (SELECT night_orders_per_user FROM grp WHERE experiment_group = 'control')
            - 1.0
        ),
        2
    ) AS lift_pct
FROM grp;
