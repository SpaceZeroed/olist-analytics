CREATE VIEW audit AS
WITH checks AS (
    SELECT count(*) AS orders, count(DISTINCT buyer) AS buyers,
           count(*) FILTER (WHERE approved IS NULL) AS missing_approval,
           count(*) FILTER (WHERE shipped IS NULL) AS missing_shipment,
           count(*) FILTER (WHERE arrived IS NULL) AS missing_arrival,
           count(*) FILTER (WHERE promised IS NULL) AS missing_promise,
           count(*) FILTER (WHERE shipped < approved) AS shipped_before_approved,
           count(*) FILTER (WHERE arrived < purchased) AS arrived_before_purchase,
           count(*) FILTER (WHERE arrived < shipped) AS arrived_before_shipped,
           count(*) FILTER (WHERE answered < arrived) AS answered_before_arrival,
           count(*) FILTER (WHERE status='delivered' AND approved IS NULL) AS delivered_no_approval,
           count(*) FILTER (WHERE status='delivered' AND arrived IS NULL) AS delivered_no_arrival,
           count(*) FILTER (WHERE status='delivered' AND delay_days IS NULL) AS excluded_from_sla,
           count(*) FILTER (WHERE gmv IS NULL) AS no_items,
           count(*) FILTER (WHERE paid_brl IS NULL) AS no_payment,
           count(*) FILTER (WHERE score IS NULL) AS no_rating,
           count(*) FILTER (WHERE seller='multi') AS multiple_sellers,
           count(*) FILTER (WHERE category='multi') AS multiple_categories,
           (SELECT count(DISTINCT customer_id) FROM orders) AS order_customer_ids,
           (SELECT count(*) FROM order_items WHERE price=0) AS zero_prices,
           (SELECT count(*) FROM order_payments WHERE payment_value=0) AS zero_payments,
           (SELECT count(*) FROM products WHERE product_category_name IS NULL) AS uncategorized_products,
           (SELECT count(*) FROM (SELECT order_id FROM order_reviews GROUP BY 1 HAVING count(*)>1) r)
               AS multiple_ratings,
           (SELECT count(*) - count(DISTINCT review_id) FROM order_reviews) AS extra_review_ids,
           (SELECT count(DISTINCT geolocation_zip_code_prefix) FROM geolocation) AS zip_prefixes,
           (SELECT count(*) FROM geolocation) AS geo_rows
    FROM fact_orders
)
SELECT key AS metric, value::bigint AS n FROM checks, jsonb_each_text(to_jsonb(checks));
