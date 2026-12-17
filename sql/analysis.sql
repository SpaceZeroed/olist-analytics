-- Reproduce the brief using psql against the finished warehouse.
SET search_path = olist, pg_catalog;
SELECT count(*) AS orders, count(DISTINCT buyer) AS buyers, sum(gmv) AS gmv,
       round(avg(gmv),2) AS aov, count(*) FILTER (WHERE order_no=2) AS returning_buyers,
       round(100*avg((order_no>1)::int),2) AS repeat_order_pct
FROM fact_orders WHERE status='delivered';

SELECT bucket, orders, late_orders, reviews, negative, negative_late,
       round(negative_rate*100,2) AS negative_pct, after_reviews, after_negative,
       round(after_negative_rate*100,2) AS after_pct
FROM mart_sla_impact WHERE dimension='overall' ORDER BY bucket_order;

SELECT dimension, segment, orders, late_orders, negative_late, round(late_rate*100,2) AS late_pct,
       round(cumulative_share*100,2) AS cumulative_pct
FROM mart_sla_impact WHERE late_rank<=4 AND dimension<>'overall' ORDER BY dimension, late_rank;

SELECT dimension, min(late_rank) FILTER (WHERE cumulative_share>=0.8) AS cover_80,
       count(*) AS segments
FROM mart_sla_impact WHERE bucket='all' AND dimension<>'overall' GROUP BY dimension;

-- A descriptive benchmark, not an identification strategy. Restrict to common support.
WITH cells AS (
    SELECT month, state, category,
           count(*) FILTER (WHERE delay_days>0) AS late_reviews,
           count(*) FILTER (WHERE delay_days>0 AND score<=2) AS late_bad,
           avg((score<=2)::int) FILTER (WHERE delay_days<=0) AS baseline
    FROM fact_orders WHERE delay_days IS NOT NULL AND score IS NOT NULL
    GROUP BY month, state, category
)
SELECT sum(late_reviews) AS matched_reviews, sum(late_bad) AS observed,
       round(sum(late_reviews*baseline)) AS expected,
       round(sum(late_bad-late_reviews*baseline)) AS gap
FROM cells WHERE baseline IS NOT NULL;

-- Diagnose the three largest flows for operations. Compare handling and transport.
SELECT route, delay_days>0 AS late, count(*) AS n,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY shipped::date-purchased::date) AS dispatch_days,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY arrived::date-shipped::date) AS transit_days,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY promised-purchased::date) AS promised_days
FROM fact_orders WHERE delay_days IS NOT NULL AND shipped BETWEEN purchased AND arrived
  AND route IN (SELECT segment FROM mart_sla_impact WHERE dimension='route' AND late_rank<=3)
GROUP BY route, late ORDER BY route, late;
