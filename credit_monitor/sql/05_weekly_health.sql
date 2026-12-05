-- 05  Weekly credit-health report per originator (what the investment team reads each Monday).
-- PAR30 = outstanding of loans 30+ DPD / total active outstanding (same for PAR1, PAR90).

CREATE OR REPLACE TABLE weekly_health AS
WITH book AS (
    SELECT originator, week_end,
           COUNT(*) FILTER (WHERE is_active)                                   AS active_loans,
           SUM(outstanding_usd) FILTER (WHERE is_active)                       AS active_outstanding_usd,
           SUM(outstanding_usd) FILTER (WHERE is_active AND dpd >= 1)          AS par1_usd,
           SUM(outstanding_usd) FILTER (WHERE is_active AND dpd >= 30)         AS par30_usd,
           SUM(outstanding_usd) FILTER (WHERE is_active AND dpd >= 90)         AS par90_usd
    FROM loan_week_status
    GROUP BY ALL
),
disb AS (
    SELECT l.originator, w.week_end, SUM(l.principal_usd) AS disbursed_usd
    FROM loans l JOIN calendar_weeks w
      ON l.origination_date BETWEEN w.week_start AND w.week_end
    GROUP BY ALL
),
coll AS (   -- cash the originator says it collected (servicer report)
    SELECT l.originator, w.week_end,
           SUM(p.amount_paid_usd) AS collected_usd
    FROM payments p JOIN loans l USING (loan_id)
    JOIN calendar_weeks w ON p.paid_date BETWEEN w.week_start AND w.week_end
    GROUP BY ALL
),
due AS (    -- what was contractually due that week
    SELECT l.originator, w.week_end, SUM(p.amount_due_usd) AS due_usd
    FROM payments p JOIN loans l USING (loan_id)
    JOIN calendar_weeks w ON p.due_date BETWEEN w.week_start AND w.week_end
    GROUP BY ALL
),
wo AS (     -- new write-offs: loans that crossed 180 DPD during the week
    SELECT originator, week_end, SUM(outstanding_usd) AS written_off_usd
    FROM loan_week_status
    WHERE dpd BETWEEN 180 AND 186 AND outstanding_usd > 0.01
    GROUP BY ALL
)
SELECT b.originator, b.week_end, b.active_loans,
       ROUND(b.active_outstanding_usd, 0)                                       AS active_outstanding_usd,
       ROUND(COALESCE(d.disbursed_usd, 0), 0)                                  AS disbursed_usd,
       ROUND(COALESCE(c.collected_usd, 0), 0)                                  AS collected_usd,
       ROUND(COALESCE(du.due_usd, 0), 0)                                       AS due_usd,
       ROUND(COALESCE(w.written_off_usd, 0), 0)                                AS written_off_usd,
       ROUND(COALESCE(b.par1_usd, 0)  / b.active_outstanding_usd, 4)           AS par1,
       ROUND(COALESCE(b.par30_usd, 0) / b.active_outstanding_usd, 4)           AS par30,
       ROUND(COALESCE(b.par90_usd, 0) / b.active_outstanding_usd, 4)           AS par90,
       -- 4-week collection efficiency smooths weekly timing noise
       ROUND(SUM(COALESCE(c.collected_usd, 0)) OVER w4
             / NULLIF(SUM(COALESCE(du.due_usd, 0)) OVER w4, 0), 4)            AS collection_eff_4w
FROM book b
LEFT JOIN disb d  USING (originator, week_end)
LEFT JOIN coll c  USING (originator, week_end)
LEFT JOIN due  du USING (originator, week_end)
LEFT JOIN wo   w  USING (originator, week_end)
WINDOW w4 AS (PARTITION BY b.originator ORDER BY b.week_end ROWS BETWEEN 3 PRECEDING AND CURRENT ROW)
ORDER BY b.originator, b.week_end;
