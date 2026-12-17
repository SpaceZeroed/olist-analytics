-- Only project objects. A dependency outside this list will abort the transaction.
CREATE SCHEMA IF NOT EXISTS olist;
SET LOCAL search_path = olist, pg_catalog;
SET LOCAL work_mem = '48MB';
DROP VIEW IF EXISTS dashboard_orders, dashboard_cohorts, audit;
DROP TABLE IF EXISTS mart_orders_funnel, mart_cohorts_retention, mart_sla_impact, fact_orders;
DROP TABLE IF EXISTS order_reviews, order_payments, order_items, orders, customers,
                     sellers, products, geolocation, category_translation;

CREATE TABLE customers (
    customer_id text PRIMARY KEY, customer_unique_id text NOT NULL,
    customer_zip_code_prefix text, customer_city text, customer_state text NOT NULL
);
CREATE TABLE sellers (
    seller_id text PRIMARY KEY, seller_zip_code_prefix text,
    seller_city text, seller_state text NOT NULL
);
CREATE TABLE category_translation (
    product_category_name text PRIMARY KEY, product_category_name_english text NOT NULL
);
-- Olist spells "lenght" this way in the CSV. Some categories have no translation.
CREATE TABLE products (
    product_id text PRIMARY KEY, product_category_name text,
    product_name_lenght int, product_description_lenght int, product_photos_qty int,
    product_weight_g numeric, product_length_cm numeric, product_height_cm numeric,
    product_width_cm numeric
);
CREATE TABLE orders (
    order_id text PRIMARY KEY, customer_id text NOT NULL REFERENCES customers,
    order_status text NOT NULL, order_purchase_timestamp timestamp NOT NULL,
    order_approved_at timestamp, order_delivered_carrier_date timestamp,
    order_delivered_customer_date timestamp, order_estimated_delivery_date timestamp
);
CREATE TABLE order_items (
    order_id text REFERENCES orders, order_item_id int, product_id text NOT NULL REFERENCES products,
    seller_id text NOT NULL REFERENCES sellers, shipping_limit_date timestamp,
    price numeric(12,2) NOT NULL, freight_value numeric(12,2),
    PRIMARY KEY (order_id, order_item_id)
);
CREATE TABLE order_payments (
    order_id text REFERENCES orders, payment_sequential int, payment_type text,
    payment_installments int, payment_value numeric(12,2),
    PRIMARY KEY (order_id, payment_sequential)
);
CREATE TABLE order_reviews (
    review_id text NOT NULL, order_id text NOT NULL REFERENCES orders,
    review_score int CHECK (review_score BETWEEN 1 AND 5),
    review_comment_title text, review_comment_message text,
    review_creation_date timestamp, review_answer_timestamp timestamp,
    PRIMARY KEY (order_id, review_id)
);
-- Multiple points and even identical records per prefix are valid in the source.
CREATE TABLE geolocation (
    geolocation_zip_code_prefix text, geolocation_lat double precision,
    geolocation_lng double precision, geolocation_city text, geolocation_state text,
    point_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY
);
