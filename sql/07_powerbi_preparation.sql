-- Q01：核对清洗表与质量视图的核心指标
WITH data_sources AS (
    SELECT
        '清洗表' AS data_source,
        order_id,
        customer_id,
        order_date,
        total_amount,
        profit_margin
    FROM ecommerce_sales_clean

    UNION ALL

    SELECT
        '质量视图' AS data_source,
        order_id,
        customer_id,
        order_date,
        total_amount,
        profit_margin
    FROM v_ecommerce_sales_quality
)
SELECT
    data_source,
    COUNT(*) AS total_rows,
    COUNT(DISTINCT order_id) AS total_orders,
    COUNT(DISTINCT customer_id) AS customer_ids,
    MIN(order_date) AS start_date,
    MAX(order_date) AS end_date,
    SUM(total_amount) AS transaction_amount,
    SUM(profit_margin) AS profit_amount,
    SUM(CASE WHEN profit_margin < 0 THEN 1 ELSE 0 END)
        AS negative_profit_rows,
    ROUND(
        SUM(total_amount)
        / NULLIF(COUNT(DISTINCT order_id), 0),
        2
    ) AS average_order_value
FROM data_sources
GROUP BY data_source
ORDER BY data_source;

-- Q02：建立Power BI交易明细视图
CREATE VIEW v_pbi_sales_detail AS
SELECT
    order_id,
    customer_id,
    product_id,
    category,
    price,
    discount,
    quantity,
    payment_method,
    order_date,
    delivery_time_days,
    region,
    returned,
    total_amount,
    shipping_cost,

    -- 原字段是利润金额，改用清晰的展示名称
    profit_margin AS profit_amount,

    customer_age,
    customer_gender,
    customer_gender_conflict,
    product_category_conflict,

    -- 月份起始日，保持DATE类型，便于排序
    CAST(
        DATE_FORMAT(order_date, '%Y-%m-01')
        AS DATE
    ) AS order_month,

    -- 当前数据版本中，完整月份为2023-10至2025-08
    CASE
        WHEN order_date >= '2023-10-01'
         AND order_date < '2025-09-01'
        THEN 1
        ELSE 0
    END AS is_complete_month

FROM v_ecommerce_sales_quality;


-- Q03：建立Power BI用户编号RFM视图
CREATE VIEW v_pbi_customer_rfm AS
WITH customer_rfm AS (
    SELECT
        customer_id,
        MIN(order_date) AS first_purchase_date,
        MAX(order_date) AS last_order_date,
        DATEDIFF(
            '2025-09-12', MAX(order_date)
        ) AS recency_days,
        COUNT(DISTINCT order_id) AS frequency_orders,
        SUM(total_amount) AS monetary_amount,
        MAX(customer_gender_conflict)
            AS customer_gender_conflict
    FROM v_ecommerce_sales_quality
    GROUP BY customer_id
)
SELECT
    customer_id,
    first_purchase_date,
    last_order_date,
    recency_days,
    frequency_orders,
    monetary_amount,
    customer_gender_conflict,

    -- 沿用第五部分已确认的分层规则
    CONCAT(
        CASE
            WHEN recency_days <= 115 THEN '相对近期'
            ELSE '间隔较长'
        END,
        ' / ',
        CASE
            WHEN frequency_orders >= 4 THEN '高频'
            ELSE '低频'
        END,
        ' / ',
        CASE
            WHEN monetary_amount >= 494.45 THEN '高金额'
            ELSE '低金额'
        END
    ) AS rfm_segment,

    -- 金额相同时按编号排序，保持结果可重复
    ROW_NUMBER() OVER (
        ORDER BY monetary_amount DESC, customer_id ASC
    ) AS monetary_rank,

    COUNT(*) OVER () AS total_customer_ids,

    CAST('2025-09-12' AS DATE) AS reference_date

FROM customer_rfm;

-- Q04：建立Power BI复购汇总视图
CREATE VIEW v_pbi_repeat_summary AS
WITH all_time_summary AS (
    SELECT
        COUNT(*) AS total_customer_ids,
        SUM(frequency_orders) AS total_orders,
        SUM(monetary_amount) AS total_transaction_amount,

        SUM(CASE
            WHEN frequency_orders = 1 THEN 1 ELSE 0
        END) AS single_purchase_ids,

        SUM(CASE
            WHEN frequency_orders >= 2 THEN 1 ELSE 0
        END) AS repeat_purchase_ids,

        SUM(CASE
            WHEN frequency_orders >= 2
            THEN monetary_amount ELSE 0
        END) AS repeat_customer_amount

    FROM v_pbi_customer_rfm
),
eligible_orders AS (
    SELECT
        r.customer_id,
        COUNT(DISTINCT es.order_id) AS orders_in_window
    FROM v_pbi_customer_rfm r
    JOIN ecommerce_sales_clean es
        ON es.customer_id = r.customer_id
        AND es.order_date BETWEEN r.first_purchase_date
            AND DATE_ADD(
                r.first_purchase_date, INTERVAL 30 DAY
            )
    WHERE r.first_purchase_date <= DATE_SUB(
        '2025-09-11', INTERVAL 30 DAY
    )
    GROUP BY r.customer_id
),
window_summary AS (
    SELECT
        COUNT(*) AS eligible_30d_ids,

        COALESCE(SUM(CASE
            WHEN orders_in_window >= 2 THEN 1 ELSE 0
        END), 0) AS repeat_30d_ids,

        COALESCE(SUM(CASE
            WHEN orders_in_window = 1 THEN 1 ELSE 0
        END), 0) AS no_repeat_30d_ids

    FROM eligible_orders
)
SELECT
    a.total_customer_ids,
    a.total_orders,
    a.total_transaction_amount,
    a.single_purchase_ids,
    a.repeat_purchase_ids,
    a.repeat_customer_amount,
    w.eligible_30d_ids,

    a.total_customer_ids - w.eligible_30d_ids
        AS insufficient_observation_ids,

    w.repeat_30d_ids,
    w.no_repeat_30d_ids,

    CAST('2025-09-11' AS DATE) AS observation_end_date

FROM all_time_summary a
CROSS JOIN window_summary w;

-- Q05：建立Power BI月份购买留存视图
CREATE VIEW v_pbi_cohort_retention AS
WITH cohort_customers AS (
    SELECT
        customer_id,
        CAST(
            DATE_FORMAT(first_purchase_date, '%Y-%m-01')
            AS DATE
        ) AS cohort_month
    FROM v_pbi_customer_rfm
    WHERE first_purchase_date >= '2023-10-01'
      AND first_purchase_date < '2025-09-01'
),
periods AS (
    SELECT 1 AS month_offset
    UNION ALL
    SELECT 2
    UNION ALL
    SELECT 3
),
purchase_months AS (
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
cohort_activity AS (
    SELECT
        c.cohort_month,
        n.month_offset,

        DATE_ADD(
            c.cohort_month,
            INTERVAL n.month_offset MONTH
        ) AS target_month,

        COUNT(DISTINCT c.customer_id) AS cohort_size,
        COUNT(DISTINCT p.customer_id) AS purchase_ids

    FROM cohort_customers c
    CROSS JOIN periods n
    LEFT JOIN purchase_months p
        ON p.customer_id = c.customer_id
        AND p.purchase_month = DATE_ADD(
            c.cohort_month,
            INTERVAL n.month_offset MONTH
        )
    GROUP BY
        c.cohort_month,
        n.month_offset
)
SELECT
    cohort_month,
    month_offset,
    CONCAT('M', month_offset) AS period_label,
    target_month,
    cohort_size,

    CASE
        WHEN LAST_DAY(target_month) <= '2025-08-31'
        THEN 1 ELSE 0
    END AS is_mature,

    CASE
        WHEN LAST_DAY(target_month) <= '2025-08-31'
        THEN purchase_ids
        ELSE NULL
    END AS retained_customer_ids

FROM cohort_activity;

-- Q06：四个Power BI视图统一验收
SELECT
    'v_pbi_sales_detail' AS view_name,
    COUNT(*) AS actual_rows,
    34500 AS expected_rows,
    CASE
        WHEN COUNT(*) = 34500
         AND COUNT(DISTINCT order_id) = 34500
         AND COUNT(DISTINCT customer_id) = 7903
         AND MIN(order_date) = '2023-09-12'
         AND MAX(order_date) = '2025-09-11'
         AND SUM(total_amount) = 5865293.05
         AND SUM(profit_amount) = 970019.41
         AND SUM(CASE
             WHEN profit_amount < 0 THEN 1 ELSE 0
         END) = 6104
         AND SUM(CASE
             WHEN is_complete_month = 1 THEN 1 ELSE 0
         END) = 33069
        THEN '通过'
        ELSE '需排查'
    END AS check_result
FROM v_pbi_sales_detail

UNION ALL

SELECT
    'v_pbi_customer_rfm',
    COUNT(*),
    7903,
    CASE
        WHEN COUNT(*) = 7903
         AND COUNT(DISTINCT customer_id) = 7903
         AND SUM(frequency_orders) = 34500
         AND SUM(monetary_amount) = 5865293.05
         AND SUM(customer_gender_conflict) = 6391
         AND COUNT(DISTINCT rfm_segment) = 8
         AND SUM(CASE
             WHEN rfm_segment = '相对近期 / 高频 / 高金额'
             THEN 1 ELSE 0
         END) = 2061
         AND COUNT(DISTINCT monetary_rank) = 7903
         AND MIN(monetary_rank) = 1
         AND MAX(monetary_rank) = 7903
         AND MIN(total_customer_ids) = 7903
         AND MAX(total_customer_ids) = 7903
         AND SUM(CASE
             WHEN monetary_rank <= CEIL(total_customer_ids * 0.2)
             THEN monetary_amount ELSE 0
         END) = 3165513.22
         AND MIN(reference_date) = '2025-09-12'
         AND MAX(reference_date) = '2025-09-12'
        THEN '通过'
        ELSE '需排查'
    END
FROM v_pbi_customer_rfm

UNION ALL

SELECT
    'v_pbi_repeat_summary',
    COUNT(*),
    1,
    CASE
        WHEN COUNT(*) = 1
         AND SUM(total_customer_ids) = 7903
         AND SUM(total_orders) = 34500
         AND SUM(total_transaction_amount) = 5865293.05
         AND SUM(single_purchase_ids) = 475
         AND SUM(repeat_purchase_ids) = 7428
         AND SUM(repeat_customer_amount) = 5781175.36
         AND SUM(eligible_30d_ids) = 7870
         AND SUM(insufficient_observation_ids) = 33
         AND SUM(repeat_30d_ids) = 1242
         AND SUM(no_repeat_30d_ids) = 6628
         AND MIN(observation_end_date) = '2025-09-11'
        THEN '通过'
        ELSE '需排查'
    END
FROM v_pbi_repeat_summary

UNION ALL

SELECT
    'v_pbi_cohort_retention',
    COUNT(*),
    69,
    CASE
        WHEN COUNT(*) = 69
         AND COUNT(DISTINCT cohort_month) = 23
         AND COUNT(DISTINCT
             CONCAT(cohort_month, '/', month_offset)
         ) = 69
         AND SUM(CASE
             WHEN month_offset = 1 THEN cohort_size ELSE 0
         END) = 7065
         AND SUM(CASE
             WHEN is_mature = 0 THEN 1 ELSE 0
         END) = 6

         -- 检查成熟标记与NULL规则
         AND SUM(CASE
             WHEN is_mature = 0
              AND LAST_DAY(target_month) > '2025-08-31'
              AND retained_customer_ids IS NULL
             THEN 0
             WHEN is_mature = 1
              AND LAST_DAY(target_month) <= '2025-08-31'
              AND retained_customer_ids BETWEEN 0 AND cohort_size
             THEN 0
             ELSE 1
         END) = 0

         -- 检查三期共同成熟分群的分母与购买人数
         AND SUM(CASE
             WHEN cohort_month <= '2025-05-01'
              AND month_offset = 1
             THEN cohort_size ELSE 0
         END) = 6975
         AND SUM(CASE
             WHEN cohort_month <= '2025-05-01'
              AND month_offset = 1
             THEN retained_customer_ids ELSE 0
         END) = 1141
         AND SUM(CASE
             WHEN cohort_month <= '2025-05-01'
              AND month_offset = 2
             THEN retained_customer_ids ELSE 0
         END) = 1116
         AND SUM(CASE
             WHEN cohort_month <= '2025-05-01'
              AND month_offset = 3
             THEN retained_customer_ids ELSE 0
         END) = 1101
        THEN '通过'
        ELSE '需排查'
    END
FROM v_pbi_cohort_retention;