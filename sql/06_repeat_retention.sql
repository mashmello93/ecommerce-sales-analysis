-- Q01：观察期内复购概况
-- 复购编号：观察期内至少有2笔不同订单的customer_id
-- Q01：观察期内复购概况
-- 复购编号：观察期内至少有2笔不同订单的customer_id
WITH customer_summary AS (
    SELECT
        customer_id,
        COUNT(DISTINCT order_id) AS order_count,
        SUM(total_amount) AS transaction_amount
    FROM v_ecommerce_sales_quality
    GROUP BY customer_id
)
SELECT
    COUNT(*) AS total_customer_ids,

    SUM(CASE WHEN order_count = 1 THEN 1 ELSE 0 END)
        AS single_purchase_ids,

    SUM(CASE WHEN order_count >= 2 THEN 1 ELSE 0 END)
        AS repeat_purchase_ids,

    ROUND(
        SUM(CASE WHEN order_count >= 2 THEN 1 ELSE 0 END)
        * 100.0 / NULLIF(COUNT(*), 0),
        2
    ) AS repeat_customer_pct,

    SUM(order_count) AS total_orders,

    ROUND(AVG(order_count), 2) AS avg_orders_per_id,

    SUM(
        CASE WHEN order_count >= 2
             THEN transaction_amount ELSE 0 END
    ) AS repeat_customer_amount,

    ROUND(
        SUM(
            CASE WHEN order_count >= 2
                 THEN transaction_amount ELSE 0 END
        ) * 100.0 / NULLIF(SUM(transaction_amount), 0),
        2
    ) AS repeat_customer_amount_pct

FROM customer_summary;

-- Q02：完整30天观察窗口内的复购
WITH first_purchase AS (
    SELECT
        customer_id,
        MIN(order_date) AS first_purchase_date
    FROM ecommerce_sales_clean
    GROUP BY customer_id
),
customer_30d AS (
    SELECT
        f.customer_id,
        COUNT(DISTINCT es.order_id) AS orders_in_window
    FROM first_purchase f
    JOIN ecommerce_sales_clean es
        ON es.customer_id = f.customer_id
        AND es.order_date BETWEEN f.first_purchase_date
            AND DATE_ADD(f.first_purchase_date, INTERVAL 30 DAY)
    WHERE f.first_purchase_date <= DATE_SUB(
        '2025-09-11', INTERVAL 30 DAY
    )
    GROUP BY f.customer_id
),
window_summary AS (
    SELECT
        COUNT(*) AS eligible_customer_ids,
        COALESCE(
            SUM(CASE WHEN orders_in_window >= 2 THEN 1 ELSE 0 END),
            0
        ) AS repeat_30d_ids
    FROM customer_30d
)
SELECT
    (SELECT COUNT(*) FROM first_purchase)
        AS total_customer_ids,

    eligible_customer_ids,

    (SELECT COUNT(*) FROM first_purchase) - eligible_customer_ids
        AS insufficient_observation_ids,

    repeat_30d_ids,

    eligible_customer_ids - repeat_30d_ids
        AS no_repeat_30d_ids,

    ROUND(
        repeat_30d_ids * 100.0
        / NULLIF(eligible_customer_ids, 0),
        2
    ) AS repeat_30d_pct

FROM window_summary;

-- Q03：首购观察月份分群的M1/M2/M3购买留存
WITH first_purchase AS (
    -- 必须先从全量数据确定首次观察购买月份
    SELECT
        customer_id,
        CAST(
            DATE_FORMAT(MIN(order_date), '%Y-%m-01')
            AS DATE
        ) AS cohort_month
    FROM ecommerce_sales_clean
    GROUP BY customer_id
),
cohort_customers AS (
    -- 排除首尾两个不完整月份的分群
    SELECT
        customer_id,
        cohort_month
    FROM first_purchase
    WHERE cohort_month >= '2023-10-01'
      AND cohort_month < '2025-09-01'
),
purchase_months AS (
    -- 每个编号每月只计一次购买
    SELECT DISTINCT
        customer_id,
        CAST(
            DATE_FORMAT(order_date, '%Y-%m-01')
            AS DATE
        ) AS purchase_month
    FROM ecommerce_sales_clean
    WHERE order_date >= '2023-10-01'
      AND order_date < '2025-09-01'
),
retention AS (
    SELECT
        c.cohort_month,
        COUNT(DISTINCT c.customer_id) AS cohort_size,

        CASE
            WHEN LAST_DAY(
                DATE_ADD(c.cohort_month, INTERVAL 1 MONTH)
            ) <= '2025-08-31'
            THEN COUNT(DISTINCT CASE
                WHEN p.purchase_month =
                     DATE_ADD(c.cohort_month, INTERVAL 1 MONTH)
                THEN c.customer_id
            END)
        END AS m1_purchase_ids,

        CASE
            WHEN LAST_DAY(
                DATE_ADD(c.cohort_month, INTERVAL 2 MONTH)
            ) <= '2025-08-31'
            THEN COUNT(DISTINCT CASE
                WHEN p.purchase_month =
                     DATE_ADD(c.cohort_month, INTERVAL 2 MONTH)
                THEN c.customer_id
            END)
        END AS m2_purchase_ids,

        CASE
            WHEN LAST_DAY(
                DATE_ADD(c.cohort_month, INTERVAL 3 MONTH)
            ) <= '2025-08-31'
            THEN COUNT(DISTINCT CASE
                WHEN p.purchase_month =
                     DATE_ADD(c.cohort_month, INTERVAL 3 MONTH)
                THEN c.customer_id
            END)
        END AS m3_purchase_ids

    FROM cohort_customers c
    LEFT JOIN purchase_months p
        ON p.customer_id = c.customer_id
        AND p.purchase_month BETWEEN
            DATE_ADD(c.cohort_month, INTERVAL 1 MONTH)
            AND DATE_ADD(c.cohort_month, INTERVAL 3 MONTH)
    GROUP BY c.cohort_month
)
SELECT
    DATE_FORMAT(cohort_month, '%Y-%m') AS cohort_month,
    cohort_size,
    m1_purchase_ids,
    ROUND(
        m1_purchase_ids * 100.0 / NULLIF(cohort_size, 0), 2
    ) AS m1_retention_pct,
    m2_purchase_ids,
    ROUND(
        m2_purchase_ids * 100.0 / NULLIF(cohort_size, 0), 2
    ) AS m2_retention_pct,
    m3_purchase_ids,
    ROUND(
        m3_purchase_ids * 100.0 / NULLIF(cohort_size, 0), 2
    ) AS m3_retention_pct
FROM retention
ORDER BY cohort_month;