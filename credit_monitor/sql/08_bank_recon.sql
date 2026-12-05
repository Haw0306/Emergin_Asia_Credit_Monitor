-- 08  Bank reconciliation: does the cash the originator REPORTS collecting actually arrive
-- in the collection account? Small weekly gaps are normal (settlement takes 1-3 days and
-- reverses next week). A gap that grows week after week is a red flag (cash diverted, commingled,
-- or collections overstated).

CREATE OR REPLACE TABLE bank_recon AS
WITH reported AS (
    SELECT l.originator, w.week_end, SUM(p.amount_paid_usd) AS reported_usd
    FROM payments p JOIN loans l USING (loan_id)
    JOIN calendar_weeks w ON p.paid_date BETWEEN w.week_start AND w.week_end
    GROUP BY ALL
),
bank AS (
    SELECT d.originator, w.week_end, SUM(d.amount_usd) AS bank_usd
    FROM bank_deposits d
    JOIN calendar_weeks w ON d.value_date BETWEEN w.week_start AND w.week_end
    GROUP BY ALL
)
SELECT r.originator, r.week_end,
       ROUND(r.reported_usd, 2)                                  AS reported_usd,
       ROUND(COALESCE(b.bank_usd, 0), 2)                         AS bank_usd,
       ROUND(COALESCE(b.bank_usd, 0) - r.reported_usd, 2)        AS variance_usd,
       ROUND(SUM(COALESCE(b.bank_usd, 0) - r.reported_usd)
             OVER (PARTITION BY r.originator ORDER BY r.week_end), 2) AS cumulative_variance_usd
FROM reported r
LEFT JOIN bank b USING (originator, week_end)
ORDER BY 1, 2;
