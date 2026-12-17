-- Strict ordered funnel. NULL month is the all-period row for each stage.
CREATE TABLE mart_orders_funnel AS
WITH events AS (
    SELECT *, CASE WHEN approved >= purchased THEN
                  CASE WHEN shipped >= approved THEN
                      CASE WHEN status = 'delivered' AND arrived >= shipped THEN
                          CASE WHEN answered >= arrived THEN 5 ELSE 4 END
                      ELSE 3 END
                  ELSE 2 END
              ELSE 1 END AS last_step
    FROM fact_orders
), stages AS (
    SELECT month, step, stage, last_step >= step AS reached,
           extract(epoch FROM elapsed) / 3600 AS hours,
           promised - purchased::date AS promised_days,
           arrived::date - purchased::date AS actual_days, delay_days
    FROM events CROSS JOIN LATERAL (VALUES
        (1,'created',NULL::interval), (2,'approved',approved-purchased),
        (3,'shipped',shipped-approved), (4,'delivered',arrived-shipped),
        (5,'reviewed',answered-arrived)
    ) AS s(step,stage,elapsed)
), stats AS (
    SELECT month, step, stage, count(*) FILTER (WHERE reached) AS orders,
           count(*) AS created,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY hours) FILTER (WHERE reached) AS p50_hours,
           percentile_cont(0.9) WITHIN GROUP (ORDER BY hours) FILTER (WHERE reached) AS p90_hours,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY actual_days)
               FILTER (WHERE reached AND step=4) AS p50_days,
           percentile_cont(0.9) WITHIN GROUP (ORDER BY actual_days)
               FILTER (WHERE reached AND step=4) AS p90_days,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY promised_days)
               FILTER (WHERE reached AND step=4) AS p50_promised_days,
           percentile_cont(0.9) WITHIN GROUP (ORDER BY promised_days)
               FILTER (WHERE reached AND step=4) AS p90_promised_days,
           avg((delay_days>0)::int) FILTER (WHERE reached AND step=4) AS late_rate
    FROM stages GROUP BY GROUPING SETS ((month,step,stage),(step,stage))
)
SELECT *, orders::numeric / created AS conversion,
       orders::numeric / nullif(lag(orders) OVER (PARTITION BY month ORDER BY step),0) AS step_rate
FROM stats;

-- Fill inactive months, stopping at the last observed purchase month of delivered orders.
CREATE TABLE mart_cohorts_retention AS
WITH activity AS (
    SELECT cohort, month, count(DISTINCT buyer) AS active_buyers,
           count(*) AS orders, sum(gmv) AS gmv,
           count(previous_purchase) AS repeats
    FROM fact_orders WHERE cohort IS NOT NULL GROUP BY cohort, month
), calendar AS (
    SELECT a.cohort, a.active_buyers AS cohort_size, m::date AS month
    FROM activity a CROSS JOIN LATERAL
        generate_series(a.cohort::timestamp,(SELECT max(month) FROM activity)::timestamp,
                        interval '1 month') m
    WHERE a.cohort = a.month
), filled AS (
    SELECT c.*, (extract(year FROM age(c.month,c.cohort))*12 +
                 extract(month FROM age(c.month,c.cohort)))::int AS age_months,
           coalesce(a.active_buyers,0) AS active_buyers, coalesce(a.orders,0) AS orders,
           coalesce(a.gmv,0) AS gmv_brl, coalesce(a.repeats,0) AS repeat_orders
    FROM calendar c LEFT JOIN activity a USING (cohort,month)
)
SELECT *, active_buyers::numeric / cohort_size AS retention,
       gmv_brl / nullif(orders,0) AS aov_brl,
       repeat_orders::numeric / nullif(orders,0) AS repeat_share,
       sum(gmv_brl) OVER (PARTITION BY cohort ORDER BY month ROWS UNBOUNDED PRECEDING)
          / cohort_size AS ltv_brl
FROM filled;
ALTER TABLE mart_cohorts_retention ADD PRIMARY KEY (cohort,age_months);

-- The denominator of a rating metric is reviewed orders. Pareto counts all late orders.
CREATE TABLE mart_sla_impact AS
WITH segments AS (
    SELECT dimension, segment, bucket, delay_days, score, answered, arrived
    FROM fact_orders CROSS JOIN LATERAL (VALUES
        ('overall','all'),('state',state),('category',category),('seller',seller),('route',route)
    ) s(dimension,segment)
    WHERE delay_days IS NOT NULL
), counts AS (
    SELECT dimension, segment, coalesce(bucket,'all') AS bucket, count(*) AS orders,
           count(*) FILTER (WHERE delay_days>0) AS late_orders, count(score) AS reviews,
           count(*) FILTER (WHERE score<=2) AS negative,
           count(*) FILTER (WHERE score<=2 AND delay_days>0) AS negative_late,
           count(score) FILTER (WHERE answered>=arrived) AS after_reviews,
           count(*) FILTER (WHERE score<=2 AND answered>=arrived) AS after_negative
    FROM segments GROUP BY dimension, segment, ROLLUP(bucket)
), ranks AS (
    SELECT dimension, segment,
           row_number() OVER w AS late_rank,
           late_orders::numeric / sum(late_orders) OVER d AS late_share,
           sum(late_orders) OVER w / sum(late_orders) OVER d AS cumulative_share
    FROM counts WHERE bucket='all'
    WINDOW d AS (PARTITION BY dimension),
           w AS (d ORDER BY late_orders DESC, segment ROWS UNBOUNDED PRECEDING)
)
SELECT c.*, CASE bucket WHEN 'all' THEN 0 WHEN 'вовремя' THEN 1 WHEN '1–3 дня' THEN 2
             WHEN '4–7 дней' THEN 3 ELSE 4 END AS bucket_order,
       late_orders::numeric / orders AS late_rate,
       negative::numeric / nullif(reviews,0) AS negative_rate,
       after_negative::numeric / nullif(after_reviews,0) AS after_negative_rate,
       r.late_rank, r.late_share, r.cumulative_share
FROM counts c LEFT JOIN ranks r ON c.bucket='all' AND r.dimension=c.dimension AND r.segment=c.segment;
ALTER TABLE mart_sla_impact ADD PRIMARY KEY (dimension,segment,bucket);
