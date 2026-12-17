-- Safe for file upload. No review text, coordinates or source customer IDs.
CREATE VIEW dashboard_orders AS
SELECT month, state, category, route,
       CASE WHEN seller='multi' THEN 'multi'
            ELSE 'S' || lpad(dense_rank() OVER (ORDER BY seller)::text,4,'0') END AS seller_code,
       dense_rank() OVER (ORDER BY buyer) AS buyer_no, order_no, cohort, age_months,
       gmv AS gmv_brl, (order_no>1)::int AS is_repeat,
       delay_days, bucket, (delay_days IS NOT NULL)::int AS eligible,
       (delay_days>0)::int AS late,
       (delay_days IS NOT NULL AND score IS NOT NULL)::int AS reviews,
       coalesce((delay_days IS NOT NULL AND score<=2)::int,0) AS negative,
       coalesce((delay_days>0 AND score<=2)::int,0) AS negative_late,
       coalesce((answered>=arrived)::int,0) AS after_arrival
FROM fact_orders WHERE status='delivered';

-- Additive numerator and denominator for DataLens filters on acquisition attributes.
CREATE VIEW dashboard_cohorts AS
WITH tagged AS (
    SELECT cohort, age_months, buyer, gmv, order_no,
           first_value(state) OVER w AS state, first_value(category) OVER w AS category
    FROM fact_orders WHERE cohort IS NOT NULL
    WINDOW w AS (PARTITION BY buyer ORDER BY order_no)
), activity AS (
    SELECT cohort, state, category, age_months, count(DISTINCT buyer) AS active_buyers,
           sum(gmv) AS gmv_brl
    FROM tagged GROUP BY cohort, state, category, age_months
), grid AS (
    SELECT s.cohort, s.state, s.category, s.active_buyers AS cohort_size, m.age_months,
           coalesce(a.active_buyers,0) AS active_buyers, coalesce(a.gmv_brl,0) AS gmv_brl
    FROM activity s JOIN mart_cohorts_retention m USING (cohort)
    LEFT JOIN activity a ON (s.cohort,s.state,s.category,m.age_months)
                          = (a.cohort,a.state,a.category,a.age_months)
    WHERE s.age_months=0
)
SELECT cohort AS month, state, category, age_months, cohort_size, active_buyers, gmv_brl,
       sum(gmv_brl) OVER (PARTITION BY cohort,state,category ORDER BY age_months) AS cumulative_brl
FROM grid;
