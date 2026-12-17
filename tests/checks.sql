-- Fail the entire rebuild if an invariant or an independently checked release total changes.
DO $$
BEGIN
    IF (SELECT count(*) FROM fact_orders) <> (SELECT count(*) FROM orders)
       OR (SELECT sum(gmv) FROM fact_orders) <> (SELECT sum(price) FROM order_items)
       OR (SELECT sum(paid_brl) FROM fact_orders) <> (SELECT sum(payment_value) FROM order_payments)
    THEN RAISE EXCEPTION 'Lost orders or join fan-out'; END IF;

    IF EXISTS (SELECT 1 FROM fact_orders f JOIN order_reviews r USING (order_id)
               WHERE r.review_answer_timestamp > f.answered OR f.score IS NULL)
    THEN RAISE EXCEPTION 'Wrong review selection'; END IF;

    IF EXISTS (SELECT 1 FROM fact_orders WHERE
        bucket IS DISTINCT FROM CASE
            WHEN delay_days BETWEEN 1 AND 3 THEN '1–3 дня'
            WHEN delay_days BETWEEN 4 AND 7 THEN '4–7 дней'
            WHEN delay_days >= 8 THEN '>7 дней'
            WHEN delay_days <= 0 THEN 'вовремя' END
        OR (delay_days IS NOT NULL AND (status<>'delivered' OR arrived IS NULL)))
    THEN RAISE EXCEPTION 'SLA boundaries'; END IF;

    IF (SELECT array_agg(orders ORDER BY step) FROM mart_orders_funnel WHERE month IS NULL)
       IS DISTINCT FROM ARRAY[99441,99281,96285,95082,89808]::bigint[]
       OR EXISTS (SELECT 1 FROM mart_orders_funnel WHERE step_rate>1 OR p50_hours<0 OR p90_hours<p50_hours)
       OR EXISTS (SELECT 1 FROM mart_orders_funnel GROUP BY step
                  HAVING sum(orders) FILTER (WHERE month IS NOT NULL) <>
                         max(orders) FILTER (WHERE month IS NULL))
    THEN RAISE EXCEPTION 'Funnel totals or chronology'; END IF;

    IF EXISTS (SELECT 1 FROM mart_cohorts_retention
               WHERE retention NOT BETWEEN 0 AND 1 OR (age_months=0 AND retention<>1)
                  OR month>date '2018-08-01' OR repeat_orders>orders)
       OR EXISTS (SELECT 1 FROM mart_cohorts_retention GROUP BY cohort
                  HAVING count(*)<>max(age_months)+1 OR max(month)<>date '2018-08-01'
                     OR round(max(ltv_brl)*max(cohort_size),2)<>sum(gmv_brl))
       OR NOT EXISTS (SELECT 1 FROM mart_cohorts_retention
                      HAVING sum(orders)=96478 AND sum(repeat_orders)=3120 AND sum(gmv_brl)=13221498.11)
    THEN RAISE EXCEPTION 'Cohort calendar, retention or financial totals'; END IF;

    IF (SELECT count(DISTINCT dimension) FROM mart_sla_impact)<>5
       OR EXISTS (SELECT 1 FROM mart_sla_impact GROUP BY dimension, bucket='all'
                  HAVING sum(orders)<>96470 OR sum(late_orders)<>6534 OR sum(reviews)<>95824
                     OR sum(negative)<>12272 OR sum(negative_late)<>3983)
       OR EXISTS (SELECT 1 FROM mart_sla_impact WHERE bucket='all' GROUP BY dimension
                  HAVING max(cumulative_share)<>1 OR abs(sum(late_share)-1)>1e-10)
    THEN RAISE EXCEPTION 'SLA denominator, double counting or Pareto'; END IF;

    IF NOT EXISTS (SELECT 1 FROM dashboard_orders HAVING count(*)=96478
                   AND count(DISTINCT buyer_no)=93358 AND sum(gmv_brl)=13221498.11
                   AND sum(late)=6534 AND sum(negative_late)=3983 AND sum(negative)=12272)
    THEN RAISE EXCEPTION 'Dashboard extract mismatch'; END IF;

    IF EXISTS (
        WITH totals AS (
            SELECT month AS cohort, age_months, sum(cohort_size) AS base, sum(active_buyers) AS active,
                   sum(gmv_brl) AS gmv, sum(cumulative_brl)/sum(cohort_size) AS ltv
            FROM dashboard_cohorts GROUP BY month,age_months
        )
        SELECT 1 FROM totals FULL JOIN mart_cohorts_retention USING (cohort,age_months)
        WHERE (base,active,gmv,ltv) IS DISTINCT FROM (cohort_size,active_buyers,gmv_brl,ltv_brl)
    ) THEN RAISE EXCEPTION 'Filtered cohorts do not reconcile'; END IF;
END $$;
