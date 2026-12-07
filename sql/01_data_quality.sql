-- 项目：电商经营表现与用户价值分析
-- 文件：01_data_quality.sql
-- 用途：检查原始数据的导入完整性与数据质量
-- 数据库：电商销售交易数据
-- 原始表：ecommerce_sales

-- 后续按 Q01、Q02 等编号逐题添加检查语句。

-- Q01：核对导入后的总记录数
-- 统计所有记录，不筛选、不去重、不修改数据。
SELECT
    COUNT(*) AS total_rows
FROM ecommerce_sales;
-- 本数据集共34500行

-- Q02：检查表结构与字段类型
-- 查看字段定义，不修改数据。
DESCRIBE ecommerce_sales;
-- 查询结果：共17个字段，与发布者说明一致。
-- order_date 为 VARCHAR，需核验日期内容后再转换。
-- 金额字段为 DOUBLE，后续清洗时评估转为 DECIMAL。
-- 所有字段允许 NULL，实际缺失情况待检查。
-- Key 列均为空，订单编号唯一性待检查。

-- Q03：检查各字段的缺失记录数
-- 文本字段：NULL、空字符串或仅含普通空格。
-- 数值字段：NULL。
SELECT
    COUNT(*) AS total_rows,
    SUM(order_id IS NULL OR TRIM(order_id) = '') AS order_id_missing,
    SUM(customer_id IS NULL OR TRIM(customer_id) = '') AS customer_id_missing,
    SUM(product_id IS NULL OR TRIM(product_id) = '') AS product_id_missing,
    SUM(category IS NULL OR TRIM(category) = '') AS category_missing,
    SUM(price IS NULL) AS price_missing,
    SUM(discount IS NULL) AS discount_missing,
    SUM(quantity IS NULL) AS quantity_missing,
    SUM(payment_method IS NULL OR TRIM(payment_method) = '') AS payment_method_missing,
    SUM(order_date IS NULL OR TRIM(order_date) = '') AS order_date_missing,
    SUM(delivery_time_days IS NULL) AS delivery_time_days_missing,
    SUM(region IS NULL OR TRIM(region) = '') AS region_missing,
    SUM(returned IS NULL OR TRIM(returned) = '') AS returned_missing,
    SUM(total_amount IS NULL) AS total_amount_missing,
    SUM(shipping_cost IS NULL) AS shipping_cost_missing,
    SUM(profit_margin IS NULL) AS profit_margin_missing,
    SUM(customer_age IS NULL) AS customer_age_missing,
    SUM(customer_gender IS NULL OR TRIM(customer_gender) = '') AS customer_gender_missing
FROM ecommerce_sales;
-- 各列无缺失值

-- Q04：检查订单编号唯一性，即检查是否有重复值
SELECT
    COUNT(*) AS total_rows,
    COUNT(DISTINCT order_id) AS unique_order_ids,
    COUNT(*) - COUNT(DISTINCT order_id) AS extra_order_id_rows
FROM ecommerce_sales;

-- 查询结果：无重复值      

-- Q05：检查日期文本格式
-- 要求长度为10个字符，形式为 YYYY-MM-DD。
SELECT
    COUNT(*) AS total_rows,
    SUM(
        CHAR_LENGTH(order_date) <> 10
        OR order_date NOT REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
    ) AS invalid_date_format_rows
FROM ecommerce_sales;

-- 查询结果：日期文本格式皆符合要求

-- Q06：检查日期有效性及实际时间范围
-- 前提：Q03无缺失，Q05日期格式检查通过。
SELECT
    SUM(
        CASE
            WHEN CAST(SUBSTRING(order_date, 1, 4) AS UNSIGNED)
                 NOT BETWEEN 1000 AND 9999
                THEN 1
            WHEN CAST(SUBSTRING(order_date, 6, 2) AS UNSIGNED)
                 NOT BETWEEN 1 AND 12
                THEN 1
            WHEN CAST(SUBSTRING(order_date, 9, 2) AS UNSIGNED)
                 NOT BETWEEN 1 AND DAY(
                     LAST_DAY(CONCAT(LEFT(order_date, 7), '-01'))
                 )
                THEN 1
            ELSE 0
        END
    ) AS invalid_date_rows,
    MIN(order_date) AS earliest_order_date,
    MAX(order_date) AS latest_order_date
FROM ecommerce_sales;
-- 查询结果：无效日期0条。
-- 最早日期：2023-09-12；最晚日期：2025-09-11。
-- 检查结论：日期有效性通过，时间范围与公开预览一致。
-- 注意：2023年9月和2025年9月均为不完整月份，
-- 后续月度比较时需单独标注或排除。

-- Q07：检查数值字段的基础范围
-- 被标记的记录需要核查，不直接删除。
-- 折扣暂按0至1的比例解释，后续核验金额计算关系。
SELECT
    COUNT(*) AS total_rows,
    SUM(price <= 0) AS non_positive_price_rows,
    SUM(quantity <= 0) AS non_positive_quantity_rows,
    SUM(total_amount <= 0) AS non_positive_amount_rows,
    SUM(discount < 0 OR discount > 1) AS invalid_discount_rows,
    SUM(shipping_cost < 0) AS negative_shipping_rows,
    SUM(delivery_time_days < 0) AS negative_delivery_days_rows,
    SUM(customer_age < 18 OR customer_age > 70) AS age_outside_range_rows,
    SUM(profit_margin < 0) AS negative_profit_rows
FROM ecommerce_sales;
-- 查询结果：总行数34500，7项基础范围异常计数均为0。
-- profit_margin 为负的记录共6104条，占比约17.69%。
-- 检查结论：本轮基础范围检查通过。
-- 保留负利润记录，后续核实利润口径并分析其分布与原因。

-- Q08：检查交易金额的计算一致性
-- 金额保留两位小数，允许差额0.01个金额单位。
WITH amount_check AS (
    SELECT
        CAST(total_amount AS DECIMAL(18, 2)) AS actual_amount,
        ROUND(
            CAST(price AS DECIMAL(18, 2))
            * quantity
            * (1 - CAST(discount AS DECIMAL(9, 6))),
            2
        ) AS expected_amount
    FROM ecommerce_sales
)
SELECT
    COUNT(*) AS total_rows,
    SUM(
        ABS(actual_amount - expected_amount) > 0.01
    ) AS amount_mismatch_rows,
    MAX(
        ABS(actual_amount - expected_amount)
    ) AS max_amount_difference
FROM amount_check;
-- 检查结果：交易金额保持一致

-- Q09：检查分类字段的取值及首尾空格
WITH categorical_values AS (
    SELECT 'category' AS field_name, category AS field_value
    FROM ecommerce_sales
    UNION ALL
    SELECT 'payment_method', payment_method
    FROM ecommerce_sales
    UNION ALL
    SELECT 'region', region
    FROM ecommerce_sales
    UNION ALL
    SELECT 'returned', returned
    FROM ecommerce_sales
    UNION ALL
    SELECT 'customer_gender', customer_gender
    FROM ecommerce_sales
)
SELECT
    field_name,
    CONCAT('[', MIN(field_value), ']') AS field_value,
    COUNT(*) AS row_count,
    SUM(
        CHAR_LENGTH(field_value)
        <> CHAR_LENGTH(TRIM(field_value))
    ) AS rows_with_edge_spaces
FROM categorical_values
GROUP BY
    field_name,
    CAST(field_value AS BINARY)
ORDER BY
    field_name,
    row_count DESC;

-- 查询结果：五个分类字段共23个不同取值。
-- 每个字段的记录数合计均为34500，首尾空格计数均为0。
-- 检查结论：未见明显拼写或大小写混用，无需据此修改分类值。


-- Q10：检查用户与商品编号的属性一致性
WITH user_check AS (
    SELECT
        customer_id,
        COUNT(DISTINCT customer_gender) AS gender_count
    FROM ecommerce_sales
    GROUP BY customer_id
),
product_check AS (
    SELECT
        product_id,
        COUNT(DISTINCT category) AS category_count
    FROM ecommerce_sales
    GROUP BY product_id
)
SELECT
    '用户编号对应性别' AS check_item,
    COUNT(*) AS total_ids,
    SUM(gender_count > 1) AS conflicting_ids,
    ROUND(
        SUM(gender_count > 1) * 100.0
        / NULLIF(COUNT(*), 0),
        2
    ) AS conflicting_pct
FROM user_check

UNION ALL

SELECT
    '商品编号对应品类',
    COUNT(*),
    SUM(category_count > 1),
    ROUND(
        SUM(category_count > 1) * 100.0
        / NULLIF(COUNT(*), 0),
        2
    )
FROM product_check;

SELECT
    customer_id,
    COUNT(DISTINCT customer_gender) AS gender_count
FROM ecommerce_sales
GROUP BY customer_id


-- 查询结果：
-- 用户编号7903个，其中6391个对应多种性别，占80.87%。
-- 商品编号24912个，其中6661个对应多个品类，占26.74%。
-- 检查结论：存在明显的编号与属性不一致问题。
-- 保留原始交易，不任意覆盖属性或删除冲突记录。
-- 后续建模及用户分析需披露这一限制。

