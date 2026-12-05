-- 04  Loan-level weekly snapshot: the core table everything else is built on.
-- For every loan and every week-end date after it was disbursed:
--   outstanding principal = principal minus principal repaid by that date
--   DPD = days since the oldest instalment that was due but not yet paid
-- A loan at 180+ DPD is treated as written off and leaves the active book.

CREATE OR REPLACE TABLE loan_week AS
WITH grid AS (
    SELECT l.loan_id, l.originator, l.principal_usd, l.origination_date, w.week_end
    FROM loans l
    JOIN calendar_weeks w ON w.week_end >= l.origination_date
),
agg AS (
    SELECT g.loan_id, g.week_end,
           g.originator, g.principal_usd, g.origination_date,
           COALESCE(SUM(CASE WHEN p.paid_date <= g.week_end
                             THEN p.principal_component_usd END), 0)          AS principal_repaid,
           MIN(CASE WHEN p.due_date <= g.week_end
                     AND (p.paid_date IS NULL OR p.paid_date > g.week_end)
                    THEN p.due_date END)                                      AS oldest_unpaid_due
    FROM grid g
    LEFT JOIN payments p ON p.loan_id = g.loan_id
    GROUP BY ALL
)
SELECT loan_id, originator, week_end, origination_date, principal_usd,
       GREATEST(principal_usd - principal_repaid, 0)                         AS outstanding_usd,
       CASE WHEN oldest_unpaid_due IS NULL THEN 0
            ELSE DATE_DIFF('day', oldest_unpaid_due, week_end) END            AS dpd
FROM agg;

-- Add bucket labels and status in one place so every report uses the same definitions.
CREATE OR REPLACE TABLE loan_week_status AS
SELECT *,
       CASE WHEN outstanding_usd <= 0.01 THEN 'Closed'
            WHEN dpd >= 180 THEN 'Written off'
            WHEN dpd >= 90  THEN '90-179'
            WHEN dpd >= 60  THEN '60-89'
            WHEN dpd >= 30  THEN '30-59'
            WHEN dpd >= 1   THEN '1-29'
            ELSE 'Current' END                                                AS bucket,
       (outstanding_usd > 0.01 AND dpd < 180)                                 AS is_active
FROM loan_week;
