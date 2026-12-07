-- 第四部分：品类结构分析
-- Q01：各品类的销售与利润贡献
WITH category_summary AS (
    SELECT
        category,
        COUNT(DISTINCT order_id) AS total_orders,
        SUM(total_amount) AS transaction_amount,
        SUM(profit_margin) AS profit_amount
    FROM ecommerce_sales_clean
    GROUP BY category
)
SELECT
    category,
    transaction_amount,
    ROUND(
        transaction_amount * 100.0
        / NULLIF(SUM(transaction_amount) OVER (), 0),
        2
    ) AS amount_share_pct, # 该品类占整体交易金额的比例
    total_orders,
    ROUND(
        transaction_amount / NULLIF(total_orders, 0),
        2
    ) AS average_order_value,
    profit_amount,
    ROUND(
        profit_amount * 100.0
        / NULLIF(transaction_amount, 0),
        2
    ) AS profit_to_amount_pct, # 该品类利润金额 ÷ 该品类交易金额
    ROUND(
        profit_amount * 100.0
        / NULLIF(SUM(profit_amount) OVER (), 0),
        2
    ) AS profit_share_pct # 该品类占整体利润金额的比例
FROM category_summary
ORDER BY transaction_amount DESC, category;
-- 七品类汇总与整体金额、订单数、利润一致。
-- Electronics与Home合计贡献74.96%的交易金额。
-- Electronics利润贡献占比低于交易金额占比。
-- Grocery利润字段合计为负，保留记录待后续分析。
-- 本题为全观察期结构，尚不能解释2025年1月的变化。

-- Q02：比较2024年12月与2025年1月的品类金额变化
WITH category_comparison AS (
    SELECT
        category,
        SUM(CASE
            WHEN order_date < '2025-01-01'
            THEN total_amount ELSE 0
        END) AS december_amount,
        SUM(CASE
            WHEN order_date >= '2025-01-01'
            THEN total_amount ELSE 0
        END) AS january_amount
    FROM ecommerce_sales_clean
    WHERE order_date >= '2024-12-01'
      AND order_date < '2025-02-01'
    GROUP BY category
),
category_changes AS (
    SELECT
        *,
        january_amount - december_amount AS amount_change
    FROM category_comparison
)
SELECT
    category,
    december_amount,
    january_amount,
    amount_change, # 1 月金额减去 12 月金额，负数表示下降
    ROUND(
        amount_change * 100.0
        / NULLIF(december_amount, 0),
        2
    ) AS amount_mom_pct, 	# 该品类自身的金额环比
    ROUND(
        amount_change * 100.0
        / NULLIF(SUM(amount_change) OVER (), 0),
        2
    ) AS net_decline_contribution_pct # 该品类变动额 ÷ 整体净变动额
FROM category_changes
ORDER BY amount_change ASC, category;
-- 品类变动额合计-53763.98，与整体变化一致。
-- Electronics减少50040.96，占整体净降额93.08%。
-- Home增长4485.67，抵消部分下降。
-- 尚未区分订单结构变化与品类内平均订单金额变化。

-- Q03：平均订单金额的品类结构与品类内变化拆解
-- 0代表2024年12月，1代表2025年1月。
WITH category_base AS (
    SELECT
        category,
        COUNT(DISTINCT CASE
            WHEN order_date < '2025-01-01' THEN order_id
        END) AS orders_0, # 12月订单数
        COUNT(DISTINCT CASE
            WHEN order_date >= '2025-01-01' THEN order_id
        END) AS orders_1, # 1月订单数
        SUM(CASE
            WHEN order_date < '2025-01-01'
            THEN total_amount ELSE 0
        END) AS amount_0, # 12月销售总额
        SUM(CASE
            WHEN order_date >= '2025-01-01'
            THEN total_amount ELSE 0
        END) AS amount_1 # 1月销售总额
    FROM ecommerce_sales_clean
    WHERE order_date >= '2024-12-01'
      AND order_date < '2025-02-01'
    GROUP BY category
),
category_metrics AS (
    SELECT
        category,
        orders_0 * 1.000000
            / NULLIF(SUM(orders_0) OVER (), 0) AS w0, # 该品类在 12 月的订单量占比
        orders_1 * 1.000000
            / NULLIF(SUM(orders_1) OVER (), 0) AS w1, # 该品类在 1 月的订单量占比
        amount_0 / NULLIF(orders_0, 0) AS p0, # 12月的客单价
        amount_1 / NULLIF(orders_1, 0) AS p1  # 1月的客单价
    FROM category_base
),
category_effects AS (
    SELECT
        *,
        (w1 - w0) * (p1 + p0) / 2 AS structure_effect, # 品类份额变化 × 该品类平均价格水平 = 这个品类因"占比变大/变小"对整体客单价贡献的变化。
        (p1 - p0) * (w1 + w0) / 2 AS within_category_effect # 品类自身价格变化 × 该品类平均份额 = 这个品类因"自己变贵/变便宜"对整体客单价贡献的变化。
    FROM category_metrics
),
result_rows AS (
    SELECT
        0 AS is_total,
        category,
        w0, w1, p0, p1,
        structure_effect,
        within_category_effect
    FROM category_effects
    UNION all
    SELECT
        1,
        '合计',
        SUM(w0),
        SUM(w1),
        SUM(w0 * p0),
        SUM(w1 * p1),
        SUM(structure_effect),
        SUM(within_category_effect)
    FROM category_effects
)
SELECT
    category,
    ROUND(w0 * 100, 2) AS december_order_share_pct,
    ROUND(w1 * 100, 2) AS january_order_share_pct,
    ROUND(p0, 2) AS december_order_value,
    ROUND(p1, 2) AS january_order_value,
    ROUND(structure_effect, 2) AS structure_effect,
    ROUND(within_category_effect, 2) AS within_category_effect,
    ROUND(
        structure_effect + within_category_effect,
        2
    ) AS total_aov_effect
FROM result_rows
ORDER BY is_total, total_aov_effect, category;

