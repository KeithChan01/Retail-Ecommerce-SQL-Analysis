/*
    Retail E-Commerce Platform — SQL Analysis
    ------------------------------------------
    Analytical queries against a retail e-commerce transactional
    database (PostgreSQL). Covers order summaries, product-level
    breakdowns, category sales trends, customer ratings, and
    refund analysis.
*/

-- 1. Order-Level Summary
-- Returns one row per order with customer info, gross/net sales,
-- refunds, and payment method.
WITH order_details AS (
    SELECT
        o.order_id,
        o.order_date,
        o.customer_id,
        o.payment_method_id,
        COUNT(DISTINCT oi.product_id) as distinct_products,
        SUM(oi.quantity) as total_quantity,
        SUM(oi.subtotal) as gross_sales,
        SUM(oi.subtotal * (1 - oi.disc_applied)) as net_sales
    FROM orders o
    LEFT JOIN orderitem oi ON o.order_id = oi.order_id
    GROUP BY o.order_id, o.order_date, o.customer_id, o.payment_method_id
),
refund_details AS (
    SELECT
        r.order_id,
        SUM(oi.subtotal * (1 - oi.disc_applied)) as total_refund
    FROM return r
    INNER JOIN orderitem oi
        ON r.order_id = oi.order_id
        AND r.product_id = oi.product_id
    GROUP BY r.order_id
)
SELECT
    od.order_id,
    od.order_date,
    c.first_name,
    c.last_name,
    c.country,
    od.distinct_products,
    od.total_quantity,
    od.gross_sales,
    od.net_sales,
    COALESCE(rd.total_refund, 0) as total_refund,
    od.net_sales - COALESCE(rd.total_refund, 0) as net_sales_after_refunds,
    p.method as payment_method
FROM order_details od
LEFT JOIN customer c ON od.customer_id = c.customer_id
LEFT JOIN refund_details rd ON od.order_id = rd.order_id
LEFT JOIN payment p ON od.payment_method_id = p.method_id
ORDER BY od.order_id;

-- 2. Order Item-Level Detail Dataset
-- Returns one row per order item with product hierarchy, pricing,
-- running index, all-time and annual sales aggregates by
-- subcategory/category, and the customer's latest product rating.
WITH base AS (
    SELECT
        o.order_id,
        o.order_date,
        o.customer_id,
        oi.product_id,
        p.name AS product_name,
        p.subcategory_id,
        sc.subcategory_name AS subcategory_name,
        sc.category_id,
        c.category_name AS category_name,
        p.price::numeric(18,2) AS price,
        oi.quantity,
        (p.price * oi.quantity)::numeric(18,2) AS subtotal,
        EXTRACT(YEAR FROM o.order_date)::int AS order_year
    FROM orders o
    JOIN orderitem oi ON oi.order_id = o.order_id
    JOIN product p    ON p.product_id = oi.product_id
    JOIN subcategory sc ON sc.subcategory_id = p.subcategory_id
    JOIN category c     ON c.category_id = sc.category_id
),

orderitem_counts AS (
    SELECT order_id, COUNT(*) AS total_orderitems
    FROM base
    GROUP BY order_id
),

subcat_alltime AS (
    SELECT subcategory_id, SUM(subtotal)::numeric(18,2) AS subcat_alltime_sales
    FROM base
    GROUP BY subcategory_id
),

cat_alltime AS (
    SELECT category_id, SUM(subtotal)::numeric(18,2) AS cat_alltime_sales
    FROM base
    GROUP BY category_id
),

subcat_annual AS (
    SELECT subcategory_id, order_year, SUM(subtotal)::numeric(18,2) AS subcat_annual_sales
    FROM base
    GROUP BY subcategory_id, order_year
),

cat_annual AS (
    SELECT category_id, order_year, SUM(subtotal)::numeric(18,2) AS cat_annual_sales
    FROM base
    GROUP BY category_id, order_year
),

latest_rating AS (
    /* Latest rating = highest rating_id */
    SELECT DISTINCT ON (customer_id, product_id)
        customer_id,
        product_id,
        ratings AS latest_rating,
        rating_id
    FROM rating
    ORDER BY customer_id, product_id, rating_id DESC
)

SELECT
    b.order_id,
    b.order_date,
    oc.total_orderitems,
    b.product_id,
    b.product_name,
    b.subcategory_name,
    b.category_name,
    b.price,
    b.quantity,
    b.subtotal,
    ROW_NUMBER() OVER (
        PARTITION BY b.order_id
        ORDER BY b.product_id
    ) AS orderitem_index,
    sa.subcat_alltime_sales,
    ca.cat_alltime_sales,
    sy.subcat_annual_sales,
    cy.cat_annual_sales,
    lr.latest_rating
FROM base b
JOIN orderitem_counts oc
    ON oc.order_id = b.order_id
JOIN subcat_alltime sa
    ON sa.subcategory_id = b.subcategory_id
JOIN cat_alltime ca
    ON ca.category_id = b.category_id
JOIN subcat_annual sy
    ON sy.subcategory_id = b.subcategory_id AND sy.order_year = b.order_year
JOIN cat_annual cy
    ON cy.category_id = b.category_id AND cy.order_year = b.order_year
LEFT JOIN latest_rating lr
    ON lr.customer_id = b.customer_id AND lr.product_id = b.product_id
ORDER BY b.order_id, orderitem_index;

-- =============================================
-- Product Analysis
-- =============================================

-- 3a. Year-over-Year Category Sales Growth & Market Share
-- Net sales (after discounts and refunds) by category per year,
-- with YoY growth % and each category's share of total sales.
WITH line_net AS (
    SELECT
        EXTRACT(YEAR FROM o.order_date)::int AS order_year,
        c.category_id,
        c.category_name,
        (p.price * oi.quantity * (1 - COALESCE(oi.disc_applied, 0)))::numeric(18,2) AS net_amt
    FROM orders o
    JOIN orderitem oi ON oi.order_id = o.order_id
    JOIN product p ON p.product_id = oi.product_id
    JOIN subcategory sc ON sc.subcategory_id = p.subcategory_id
    JOIN category c ON c.category_id = sc.category_id
),

refunds_cat AS (
        SELECT
        EXTRACT(YEAR FROM o.order_date)::int AS order_year,
        c.category_id,
        SUM(p.price * (1 - COALESCE(oi.disc_applied, 0)))::numeric(18,2) AS refund_value
    FROM return r
    JOIN orders o ON o.order_id = r.order_id
    JOIN orderitem oi ON oi.order_id = r.order_id AND oi.product_id = r.product_id
    JOIN product p ON p.product_id = r.product_id
    JOIN subcategory sc ON sc.subcategory_id = p.subcategory_id
    JOIN category c ON c.category_id = sc.category_id
    GROUP BY 1, 2
),

cat_year AS (
    SELECT
        ln.order_year,
        ln.category_id,
        ln.category_name,
        SUM(ln.net_amt)::numeric(18,2) AS net_before_refund,
        (SUM(ln.net_amt) - COALESCE(rc.refund_value, 0))::numeric(18,2) AS net_after_refund
    FROM line_net ln
    LEFT JOIN refunds_cat rc
        ON rc.order_year = ln.order_year
       AND rc.category_id = ln.category_id
    GROUP BY ln.order_year, ln.category_id, ln.category_name, rc.refund_value
),

with_yoy AS (
    SELECT
        cy.order_year,
        cy.category_id,
        cy.category_name,
        cy.net_after_refund,
        LAG(cy.net_after_refund) OVER (
            PARTITION BY cy.category_id
            ORDER BY cy.order_year
        ) AS prev_year_net
    FROM cat_year cy
),

totals AS (
    SELECT
        order_year,
        SUM(net_after_refund)::numeric(18,2) AS total_year_net
    FROM cat_year
    GROUP BY order_year
)

SELECT
    wy.order_year,
    wy.category_id,
    wy.category_name,
    wy.net_after_refund,
    wy.prev_year_net,
    CASE
        WHEN wy.prev_year_net IS NULL THEN NULL
        ELSE ROUND(
            100.0 * (wy.net_after_refund - wy.prev_year_net)
            / NULLIF(wy.prev_year_net, 0),
            2
        )
    END AS yoy_percent,
    ROUND(
        100.0 * wy.net_after_refund
        / NULLIF(t.total_year_net, 0),
        2
    ) AS category_share_percent
FROM with_yoy wy
JOIN totals t
  ON t.order_year = wy.order_year
ORDER BY wy.order_year, wy.category_name;

-- 3b. Subcategory Rankings by Average Customer Rating & Refund Value
-- Ranks every subcategory by its average latest customer rating
-- and lists the monetary value of returns.
WITH latest_rating AS (
    SELECT DISTINCT ON (customer_id, product_id)
        customer_id,
        product_id,
        ratings AS rating_value,
        rating_id
    FROM rating
    ORDER BY customer_id, product_id, rating_id DESC
),

refunds AS (
    SELECT
        r.order_id,
        r.product_id,
        COUNT(*) AS units_refunded
    FROM return r
    GROUP BY r.order_id, r.product_id
),

refund_values AS (
    SELECT
        p.subcategory_id,
        SUM(rv.units_refunded * (p.price * (1 - COALESCE(oi.disc_applied, 0))))::numeric(18,2) AS refund_value
    FROM refunds rv
    JOIN orderitem oi
        ON oi.order_id = rv.order_id
       AND oi.product_id = rv.product_id
    JOIN product p
        ON p.product_id = rv.product_id
    GROUP BY p.subcategory_id
),

ratings_by_subcat AS (
    SELECT
        p.subcategory_id,
        AVG(lr.rating_value)::numeric(10,2) AS avg_rating,
        COUNT(*) AS num_ratings
    FROM latest_rating lr
    JOIN product p ON p.product_id = lr.product_id
    GROUP BY p.subcategory_id
)

SELECT
    sc.subcategory_id,
    sc.subcategory_name,
    rbs.avg_rating,
    rbs.num_ratings,
    COALESCE(rv.refund_value, 0) AS refund_value,
    RANK() OVER (ORDER BY rbs.avg_rating DESC) AS rating_rank
FROM subcategory sc
LEFT JOIN ratings_by_subcat rbs ON rbs.subcategory_id = sc.subcategory_id
LEFT JOIN refund_values rv ON rv.subcategory_id = sc.subcategory_id
ORDER BY rating_rank;

-- 3c. Most Frequently Co-Purchased Subcategory Pairs
-- Identifies the top 50 subcategory pairs that appear together
-- in the same order most often.
WITH order_subcats AS (
    SELECT DISTINCT
        o.order_id,
        sc.subcategory_id,
        sc.subcategory_name
    FROM orders o
    JOIN orderitem oi ON oi.order_id = o.order_id
    JOIN product p ON p.product_id = oi.product_id
    JOIN subcategory sc ON sc.subcategory_id = p.subcategory_id
),

pairs AS (
    SELECT
        a.order_id,
        a.subcategory_id AS subcat_a_id,
        a.subcategory_name AS subcat_a_name,
        b.subcategory_id AS subcat_b_id,
        b.subcategory_name AS subcat_b_name
    FROM order_subcats a
    JOIN order_subcats b
      ON a.order_id = b.order_id
     AND a.subcategory_id < b.subcategory_id
),

pair_counts AS (
    SELECT
        subcat_a_id,
        subcat_a_name,
        subcat_b_id,
        subcat_b_name,
        COUNT(DISTINCT order_id) AS orders_with_pair
    FROM pairs
    GROUP BY subcat_a_id, subcat_a_name, subcat_b_id, subcat_b_name
)

SELECT
    subcat_a_name,
    subcat_b_name,
    orders_with_pair
FROM pair_counts
ORDER BY orders_with_pair DESC, subcat_a_name, subcat_b_name
LIMIT 50;

-- 3d. Subcategory Refund Rate Analysis
/* Which subcategories have the highest refund rate by value?

   Refund rate by value = total refund value / total net sales
   Net sales = price * quantity * (1 - disc_applied)
   Refund value = count(return rows) * price * (1 - disc_applied) */

WITH line_net AS (
    SELECT
        sc.subcategory_id,
        sc.subcategory_name,
        (p.price * oi.quantity * (1 - COALESCE(oi.disc_applied, 0)))::numeric(18,2) AS net_amt
    FROM orders o
    JOIN orderitem oi ON oi.order_id = o.order_id
    JOIN product p ON p.product_id = oi.product_id
    JOIN subcategory sc ON sc.subcategory_id = p.subcategory_id
),

subcat_sales AS (
    SELECT
        subcategory_id,
        subcategory_name,
        SUM(net_amt)::numeric(18,2) AS net_sales
    FROM line_net
    GROUP BY subcategory_id, subcategory_name
),

refund_units AS (
    SELECT
        r.order_id,
        r.product_id,
        COUNT(*) AS units_refunded
    FROM return r
    GROUP BY r.order_id, r.product_id
),

refund_value_subcat AS (
    SELECT
        sc.subcategory_id,
        SUM(ru.units_refunded * (p.price * (1 - COALESCE(oi.disc_applied, 0))))::numeric(18,2) AS refund_value
    FROM refund_units ru
    JOIN orderitem oi
        ON oi.order_id = ru.order_id
       AND oi.product_id = ru.product_id
    JOIN product p ON p.product_id = ru.product_id
    JOIN subcategory sc ON sc.subcategory_id = p.subcategory_id
    GROUP BY sc.subcategory_id
)

SELECT
    ss.subcategory_id,
    ss.subcategory_name,
    ss.net_sales,
    COALESCE(rv.refund_value, 0) AS refund_value,
    ROUND(
        100.0 * COALESCE(rv.refund_value, 0) / NULLIF(ss.net_sales, 0),
        2
    ) AS refund_rate_percent,
    RANK() OVER (ORDER BY
        COALESCE(rv.refund_value, 0) / NULLIF(ss.net_sales, 0) DESC
    ) AS refund_rate_rank
FROM subcat_sales ss
LEFT JOIN refund_value_subcat rv
    ON rv.subcategory_id = ss.subcategory_id
ORDER BY refund_rate_rank;


