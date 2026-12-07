-- 第三部分：整体经营概览
-- Q01：计算整个观察期的经营规模
select 
min(es.order_date ) as start_date,  # 起始时间
max(es.order_date ) as end_date,    # 结束时间
sum(total_amount) as total_transaction_amount,  # 总金额
count(distinct es.customer_id) as purchasing_customer_ids, # 总人数
count(distinct es.order_id ) as total_orders, # 总订单数
round(
sum(es.total_amount)/nullif(count(distinct es.order_id),0),2
) as average_order_value # 平均订单金额
from ecommerce_sales_clean es; 
-- 查询结果：交易金额5865293.05，用户编号7903个，
-- 订单34500笔，平均订单金额170.01。
-- 观察期：2023-09-12至2025-09-11。
-- 本题描述整体规模，趋势与变化来源待后续分析。

-- Q02：完整月份的经营趋势与环比
-- 比较范围：2023年10月至2025年8月。
WITH RECURSIVE month_calendar AS (
    SELECT CAST('2023-10-01' AS DATE) AS month_start

    UNION ALL

    SELECT DATE_ADD(month_start, INTERVAL 1 MONTH)
    FROM month_calendar
    WHERE month_start < '2025-08-01'
),
monthly_sales AS (
    SELECT
        m.month_start,
        COALESCE(SUM(s.total_amount), 0) AS transaction_amount,
        COUNT(DISTINCT s.order_id) AS total_orders
    FROM month_calendar AS m
    LEFT JOIN ecommerce_sales_clean AS s
        ON s.order_date >= m.month_start
       AND s.order_date < DATE_ADD(m.month_start, INTERVAL 1 MONTH)
    GROUP BY m.month_start
),
monthly_with_previous AS (
    SELECT
        month_start,
        transaction_amount,
        total_orders,
        LAG(transaction_amount) OVER (
            ORDER BY month_start
        ) AS previous_amount,
        LAG(total_orders) OVER (
            ORDER BY month_start
        ) AS previous_orders
    FROM monthly_sales
)
SELECT
    DATE_FORMAT(month_start, '%Y-%m') AS sales_month,
    transaction_amount,
    total_orders,
    ROUND(
        (transaction_amount - previous_amount)
        * 100.0 / NULLIF(previous_amount, 0),
        2
    ) AS amount_mom_pct,
    ROUND(
        (total_orders - previous_orders)
        * 100.0 / NULLIF(previous_orders, 0),
        2
    ) AS orders_mom_pct
FROM monthly_with_previous
ORDER BY month_start;

-- 完整月份交易金额合计5622309.28，订单33069笔。
-- 月度金额呈波动，尚未显示持续单向增长。
-- 2025年1月金额环比下降19.33%，订单量下降1.84%，
-- 可作为后续变化来源拆解的重点月份。

-- Q03：完整月份的利润表现
-- 利润占比＝利润字段合计÷交易金额合计。
with recursive month_calendar as (
	select 
	cast('2023-10-01' as date) as month_start
	
	union all 
	
	select 
	date_add(month_start,interval 1 month)
	from month_calendar
	where month_start < '2025-08-01'
),
monthly_profit as(
	select
	m.month_start ,
	coalesce(sum(s.total_amount),0) as transaction_amount,
	coalesce(sum(s.profit_margin),0) as profit_amount,
	count(distinct s.order_id) as total_orders,
	count(distinct case when s.profit_margin <0 then s.order_id end) as negative_profit_orders
	
	from month_calendar m
	left join ecommerce_sales_clean s
	on s.order_date >=m.month_start 
	and s.order_date < date_add(m.month_start ,interval 1 month)
	group by m.month_start
) 
SELECT
    DATE_FORMAT(month_start, '%Y-%m') AS sales_month,
    transaction_amount,
    profit_amount,
    ROUND(
        profit_amount * 100.0
        / NULLIF(transaction_amount, 0),
        2
    ) AS profit_to_amount_pct,
    negative_profit_orders,
    ROUND(
        negative_profit_orders * 100.0
        / NULLIF(total_orders, 0),
        2
    ) AS negative_profit_order_pct
FROM monthly_profit
ORDER BY month_start;
-- 完整月份利润字段合计929945.47，占交易金额16.54%。
-- 交易金额最高的月份并非利润最高月份。
-- 2025年1月交易金额下降19.33%，利润下降16.50%，
-- 但利润占比上升0.54个百分点，变化来源待Q04拆解。

-- Q04：拆解2025年1月相对2024年12月的交易金额变化
WITH monthly_sales AS (
    SELECT
        DATE_FORMAT(order_date, '%Y-%m') AS sales_month,
        SUM(total_amount) AS transaction_amount,
        COUNT(DISTINCT customer_id) AS purchasing_customer_ids,
        COUNT(DISTINCT order_id) AS total_orders
    FROM ecommerce_sales_clean
    WHERE order_date >= '2024-12-01'
      AND order_date < '2025-02-01'
    GROUP BY DATE_FORMAT(order_date, '%Y-%m')
),
monthly_factors AS (
    SELECT
        *,
        total_orders * 1.000000
            / NULLIF(purchasing_customer_ids, 0)
            AS orders_per_customer,
        transaction_amount / NULLIF(total_orders, 0)
            AS average_order_value
    FROM monthly_sales
)
SELECT
    sales_month,
    transaction_amount,
    purchasing_customer_ids,
    total_orders,
    ROUND(orders_per_customer, 4) AS orders_per_customer,
    ROUND(average_order_value, 2) AS average_order_value,
    ROUND(
        (
            transaction_amount
            / NULLIF(
                LAG(transaction_amount) OVER (ORDER BY sales_month),
                0
            ) - 1
        ) * 100,
        2
    ) AS amount_mom_pct,
    ROUND(
        (
            purchasing_customer_ids
            / NULLIF(
                LAG(purchasing_customer_ids) OVER (ORDER BY sales_month),
                0
            ) - 1
        ) * 100,
        2
    ) AS customer_ids_mom_pct, # 购买用户编号环比增长率
    ROUND(
        (
            orders_per_customer
            / NULLIF(
                LAG(orders_per_customer) OVER (ORDER BY sales_month),
                0
            ) - 1
        ) * 100,
        2
    ) AS frequency_mom_pct,  # 人均订单数
    ROUND(
        (
            average_order_value
            / NULLIF(
                LAG(average_order_value) OVER (ORDER BY sales_month),
                0
            ) - 1
        ) * 100,
        2
    ) AS order_value_mom_pct  # 平均订单金额
FROM monthly_factors
ORDER BY sales_month;
-- 2025年1月交易金额环比下降19.33%。
-- 购买用户编号数下降2.72%，人均订单数上升0.91%，
-- 平均订单金额下降17.82%，是主要指标变化来源。
-- 本题为指标拆解，尚未确定具体业务原因。





