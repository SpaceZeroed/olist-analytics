CREATE INDEX ON customers (customer_unique_id);
CREATE INDEX ON orders (customer_id);
CREATE INDEX ON orders (order_purchase_timestamp);
CREATE INDEX ON order_items (product_id);
CREATE INDEX ON order_items (seller_id);
CREATE INDEX ON order_reviews (order_id, review_answer_timestamp DESC, review_id);
CREATE INDEX ON geolocation (geolocation_zip_code_prefix);

-- One basket, one payment total and one final rating per order before any join.
CREATE TABLE fact_orders AS
WITH baskets AS (
    SELECT i.order_id, sum(i.price) AS gmv,
           CASE WHEN count(DISTINCT i.seller_id) > 1 THEN 'multi'
                ELSE min(i.seller_id) END AS seller,
           CASE WHEN count(DISTINCT s.seller_state) > 1 THEN 'multi'
                ELSE min(s.seller_state) END AS origin,
           CASE WHEN count(DISTINCT coalesce(p.product_category_name,'unknown')) > 1 THEN 'multi'
                ELSE min(coalesce(t.product_category_name_english,p.product_category_name,'unknown'))
           END AS category
    FROM order_items i JOIN products p USING (product_id)
    JOIN sellers s USING (seller_id)
    LEFT JOIN category_translation t USING (product_category_name)
    GROUP BY i.order_id
), paid AS (
    SELECT order_id, sum(payment_value) AS paid_brl FROM order_payments GROUP BY order_id
), ratings AS (
    SELECT order_id, review_score, review_answer_timestamp,
           row_number() OVER (PARTITION BY order_id ORDER BY review_answer_timestamp DESC NULLS LAST,
                              review_id) AS rn
    FROM order_reviews
), base AS (
    SELECT o.order_id, c.customer_unique_id AS buyer, c.customer_state AS state,
           b.category, b.seller, b.origin || ' → ' || c.customer_state AS route,
           b.gmv, p.paid_brl, o.order_status AS status,
           o.order_purchase_timestamp AS purchased, o.order_approved_at AS approved,
           o.order_delivered_carrier_date AS shipped, o.order_delivered_customer_date AS arrived,
           o.order_estimated_delivery_date::date AS promised,
           r.review_score AS score, r.review_answer_timestamp AS answered
    FROM orders o JOIN customers c USING (customer_id)
    LEFT JOIN baskets b USING (order_id) LEFT JOIN paid p USING (order_id)
    LEFT JOIN ratings r ON r.order_id = o.order_id AND r.rn = 1
), delivery AS (
    SELECT *, date_trunc('month', purchased)::date AS month,
           CASE WHEN status = 'delivered' AND arrived >= purchased AND promised >= purchased::date
                THEN arrived::date - promised END AS delay_days
    FROM base
), history AS (
    SELECT order_id, row_number() OVER w AS order_no,
           date_trunc('month', first_value(purchased) OVER w)::date AS cohort,
           lag(purchased) OVER w AS previous_purchase
    FROM delivery WHERE status = 'delivered'
    WINDOW w AS (PARTITION BY buyer ORDER BY purchased, order_id)
)
SELECT d.*, h.order_no, h.cohort, h.previous_purchase,
       (extract(year FROM age(month,cohort)) * 12 + extract(month FROM age(month,cohort)))::int
           AS age_months,
       CASE WHEN delay_days <= 0 THEN 'вовремя' WHEN delay_days <= 3 THEN '1–3 дня'
            WHEN delay_days <= 7 THEN '4–7 дней' WHEN delay_days > 7 THEN '>7 дней' END AS bucket
FROM delivery d LEFT JOIN history h USING (order_id);

ALTER TABLE fact_orders ADD PRIMARY KEY (order_id);
CREATE INDEX ON fact_orders (month, state, category);
CREATE INDEX ON fact_orders (cohort, age_months);
ANALYZE fact_orders;
