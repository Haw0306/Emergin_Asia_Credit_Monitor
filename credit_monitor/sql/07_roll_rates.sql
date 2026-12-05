-- 07  Roll rates: where did last month's balance in each DPD bucket go this month?
-- Uses the last reporting week of Oct 2026 and Nov 2026. Balance-weighted by the starting outstanding.
-- Key line to watch: 30-59 -> 60-89 and 60-89 -> 90-179 (loans that do not cure).

CREATE OR REPLACE TABLE roll_rates AS
WITH ends AS (
    SELECT MAX(week_end) FILTER (WHERE week_end < DATE '2026-11-01') AS m0,
           MAX(week_end)                                              AS m1
    FROM calendar_weeks
),
pairs AS (
    SELECT a.originator, a.bucket AS from_bucket, b.bucket AS to_bucket,
           a.outstanding_usd
    FROM loan_week_status a
    JOIN loan_week_status b ON a.loan_id = b.loan_id
    JOIN ends e ON a.week_end = e.m0 AND b.week_end = e.m1
    WHERE a.is_active
),
moved AS (
    SELECT originator, from_bucket, to_bucket, SUM(outstanding_usd) AS bal
    FROM pairs GROUP BY originator, from_bucket, to_bucket
)
SELECT originator, from_bucket, to_bucket,
       ROUND(bal / SUM(bal) OVER (PARTITION BY originator, from_bucket), 4) AS share_of_balance
FROM moved
ORDER BY originator, from_bucket, to_bucket;
