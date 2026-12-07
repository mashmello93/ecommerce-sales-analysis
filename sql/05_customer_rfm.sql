-- 第五部分：用户价值与RFM
-- Q01：计算模拟用户编号的RFM指标
-- 固定基准日：2025-09-12
SELECT
    customer_id,
    MAX(order_date) AS last_order_date,
    DATEDIFF(
        '2025-09-12',
        MAX(order_date)
    ) AS recency_days, # r:最后一次消费距离基准日期的差值
    COUNT(DISTINCT order_id) AS frequency_orders, # 用户订单数
    SUM(total_amount) AS monetary_amount, # 用户累计消费金额
    MAX(customer_gender_conflict) AS customer_gender_conflict
FROM v_ecommerce_sales_quality
GROUP BY customer_id
ORDER BY monetary_amount DESC, customer_id;

-- Q02：使用中位数阈值进行RFM相对分层
WITH rfm AS (
    SELECT
        customer_id,
        DATEDIFF(
            '2025-09-12', MAX(order_date)
        ) AS recency_days,
        COUNT(DISTINCT order_id) AS frequency_orders,
        SUM(total_amount) AS monetary_amount,
        MAX(customer_gender_conflict) AS gender_conflict
    FROM v_ecommerce_sales_quality
    GROUP BY customer_id
),
segmented AS (
    SELECT
        *,
        CONCAT(
            CASE WHEN recency_days <= 115
                THEN '相对近期' ELSE '间隔较长' END,
            ' / ',
            CASE WHEN frequency_orders >= 4
                THEN '高频' ELSE '低频' END,
            ' / ',
            CASE WHEN monetary_amount >= 494.45
                THEN '高金额' ELSE '低金额' END
        ) AS rfm_segment
    FROM rfm
),
segment_summary AS (
    SELECT
        rfm_segment,
        COUNT(*) AS customer_id_count,
        SUM(monetary_amount) AS transaction_amount,
        AVG(recency_days) AS average_recency_days,
        AVG(frequency_orders) AS average_frequency,
        SUM(gender_conflict) AS gender_conflict_ids
    FROM segmented
    GROUP BY rfm_segment
)
SELECT
    rfm_segment,
    customer_id_count,
    ROUND(
        customer_id_count * 100.0
        / NULLIF(SUM(customer_id_count) OVER (), 0),
        2
    ) AS customer_share_pct,
    transaction_amount,
    ROUND(
        transaction_amount * 100.0
        / NULLIF(SUM(transaction_amount) OVER (), 0),
        2
    ) AS amount_share_pct,
    ROUND(average_recency_days, 1) AS average_recency_days,
    ROUND(average_frequency, 2) AS average_frequency,
    ROUND(
        transaction_amount / NULLIF(customer_id_count, 0),
        2
    ) AS average_monetary_amount,
    gender_conflict_ids
FROM segment_summary
ORDER BY transaction_amount DESC, rfm_segment;
-- 八组汇总与Q01一致，分层完整且互斥。
-- 高频、高金额两组合计占40.92%的编号，贡献71.60%的交易金额。
-- 此为RFM组合贡献，不等同于TOP20%金额集中度。
-- 保留身份与属性一致性限制，不直接形成真实运营名单。


-- Q03：按累计交易金额，分析 TOP 10%、20%、50% 编号的贡献
WITH customer_amount AS (
    SELECT
        customer_id,
        SUM(total_amount) AS monetary_amount,
        MAX(customer_gender_conflict) AS gender_conflict
    FROM v_ecommerce_sales_quality
    GROUP BY customer_id
),
ranked AS (
    SELECT
        customer_id,
        monetary_amount,
        gender_conflict,
        ROW_NUMBER() OVER (
            ORDER BY monetary_amount DESC, customer_id ASC
        ) AS amount_rank,
        COUNT(*) OVER () AS total_customer_ids,
        SUM(monetary_amount) OVER () AS total_transaction_amount
    FROM customer_amount
),
thresholds AS (
    SELECT 10 AS target_top_pct
    UNION ALL
    SELECT 20
    UNION ALL
    SELECT 50
)
SELECT
    t.target_top_pct,
    COUNT(*) AS included_customer_ids,
    ROUND(
        COUNT(*) * 100.0 / MAX(r.total_customer_ids),
        2
    ) AS actual_customer_pct,
    SUM(r.monetary_amount) AS top_transaction_amount,
    ROUND(
        SUM(r.monetary_amount) * 100.0
        / NULLIF(MAX(r.total_transaction_amount), 0),
        2
    ) AS amount_share_pct,
    SUM(r.gender_conflict) AS gender_conflict_ids
FROM thresholds t
JOIN ranked r
    ON r.amount_rank <= CEIL(
        r.total_customer_ids * t.target_top_pct / 100.0
    )
GROUP BY t.target_top_pct
ORDER BY t.target_top_pct;