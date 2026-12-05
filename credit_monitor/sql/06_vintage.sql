-- 06  Vintage (cohort) analysis: share of each month's disbursed principal that has EVER reached 90+ DPD,
-- by months on book (MOB). Comparing cohorts at the same MOB shows whether NEW lending is getting worse,
-- which a portfolio PAR figure can hide while the book is growing fast.

CREATE OR REPLACE TABLE vintage_90plus AS
WITH first90 AS (   -- first date each loan reached 90 DPD (an instalment unpaid 90+ days)
    SELECT p.loan_id,
           MIN(p.due_date + INTERVAL 90 DAY) AS first_90_date
    FROM payments p
    WHERE (p.paid_date IS NULL OR DATE_DIFF('day', p.due_date, p.paid_date) >= 90)
      AND p.due_date + INTERVAL 90 DAY <= DATE '2026-11-29'
    GROUP BY p.loan_id
),
base AS (
    SELECT l.originator, DATE_TRUNC('month', l.origination_date) AS cohort,
           l.principal_usd,
           CASE WHEN f.first_90_date IS NULL THEN NULL
                ELSE DATE_DIFF('month', DATE_TRUNC('month', l.origination_date),
                               DATE_TRUNC('month', f.first_90_date)) END AS mob_90
    FROM loans l LEFT JOIN first90 f USING (loan_id)
),
mobs AS (SELECT * FROM range(4, 13) t(mob))   -- first 90+ can only appear from MOB 4
SELECT b.originator, CAST(b.cohort AS DATE) AS cohort, m.mob,
       ROUND(SUM(CASE WHEN b.mob_90 <= m.mob THEN b.principal_usd ELSE 0 END)
             / SUM(b.principal_usd), 4) AS cum_90plus_rate
FROM base b CROSS JOIN mobs m
-- only show a MOB once the whole cohort has had time to reach it
WHERE b.cohort + TO_MONTHS(CAST(m.mob AS INTEGER)) + INTERVAL 1 MONTH <= DATE '2026-11-29'
GROUP BY ALL
ORDER BY 1, 2, 3;
