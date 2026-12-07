-- C01：建立清洗表并转换字段类型
-- 保留原表及全部交易，不重新计算交易金额。
CREATE TABLE ecommerce_sales_clean AS
SELECT
    order_id,
    customer_id,
    product_id,
    category,
    CAST(price AS DECIMAL(18, 2)) AS price,
    CAST(discount AS DECIMAL(9, 6)) AS discount,
    quantity,
    payment_method,
    CAST(order_date AS DATE) AS order_date,
    delivery_time_days,
    region,
    returned,
    CAST(total_amount AS DECIMAL(18, 2)) AS total_amount,
    CAST(shipping_cost AS DECIMAL(18, 2)) AS shipping_cost,
    CAST(profit_margin AS DECIMAL(18, 2)) AS profit_margin,
    customer_age,
    customer_gender
FROM ecommerce_sales;
-- 新建 ecommerce_sales_clean，原表保持不变。
-- 将日期转为 DATE，金额保留两位小数，折扣保留六位小数。
-- 保留全部记录，包括负利润和属性冲突记录。

-- C02：建立质量标记视图
-- 标记为1表示同一编号对应多种属性，0表示未发现该类冲突。
CREATE VIEW v_ecommerce_sales_quality AS
WITH user_flags AS (
    SELECT
        customer_id,
        CASE
            WHEN COUNT(DISTINCT customer_gender) > 1 THEN 1
            ELSE 0
        END AS customer_gender_conflict
    FROM ecommerce_sales_clean
    GROUP BY customer_id
),
product_flags AS (
    SELECT
        product_id,
        CASE
            WHEN COUNT(DISTINCT category) > 1 THEN 1
            ELSE 0
        END AS product_category_conflict
    FROM ecommerce_sales_clean
    GROUP BY product_id
)
SELECT
    s.*,
    u.customer_gender_conflict,
    p.product_category_conflict
FROM ecommerce_sales_clean AS s
LEFT JOIN user_flags AS u
    ON s.customer_id = u.customer_id
LEFT JOIN product_flags AS p
    ON s.product_id = p.product_id;


-- C03：统一验收清洗结果
WITH type_check AS (
    SELECT
        table_name,
        SUM(
            (column_name = 'order_date' AND data_type = 'date')
            OR (
                column_name IN (
                    'price', 'total_amount',
                    'shipping_cost', 'profit_margin'
                )
                AND data_type = 'decimal'
                AND numeric_precision = 18
                AND numeric_scale = 2
            )
            OR (
                column_name = 'discount'
                AND data_type = 'decimal'
                AND numeric_precision = 9
                AND numeric_scale = 6
            )
        ) AS matched_type_columns
    FROM information_schema.columns
    WHERE table_schema = DATABASE()
      AND table_name IN (
          'ecommerce_sales_clean',
          'v_ecommerce_sales_quality'
      )
    GROUP BY table_name
)
SELECT
    '原始表' AS data_source,
    COUNT(*) AS total_rows,
    COUNT(DISTINCT order_id) AS unique_orders,
    MIN(order_date) AS earliest_date,
    MAX(order_date) AS latest_date,
    SUM(CAST(total_amount AS DECIMAL(18, 2))) AS total_amount_sum,
    SUM(CAST(profit_margin AS DECIMAL(18, 2))) AS profit_sum,
    SUM(profit_margin < 0) AS negative_profit_rows,
    NULL AS conflicting_users,
    NULL AS conflicting_products,
    NULL AS matched_type_columns
FROM ecommerce_sales

UNION ALL

SELECT
    '清洗表',
    COUNT(*),
    COUNT(DISTINCT order_id),
    MIN(order_date),
    MAX(order_date),
    SUM(total_amount),
    SUM(profit_margin),
    SUM(profit_margin < 0),
    NULL,
    NULL,
    (SELECT matched_type_columns
     FROM type_check
     WHERE table_name = 'ecommerce_sales_clean')
FROM ecommerce_sales_clean

UNION ALL

SELECT
    '质量视图',
    COUNT(*),
    COUNT(DISTINCT order_id),
    MIN(order_date),
    MAX(order_date),
    SUM(total_amount),
    SUM(profit_margin),
    SUM(profit_margin < 0),
    COUNT(DISTINCT CASE
        WHEN customer_gender_conflict = 1 THEN customer_id
    END),
    COUNT(DISTINCT CASE
        WHEN product_category_conflict = 1 THEN product_id
    END),
    (SELECT matched_type_columns
     FROM type_check
     WHERE table_name = 'v_ecommerce_sales_quality')
FROM v_ecommerce_sales_quality;
