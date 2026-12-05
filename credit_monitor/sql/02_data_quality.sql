-- 02  Data-quality checks. Each check returns: what failed, how many rows, an example, and what to do.
-- Run these BEFORE any metric. A metric built on a broken tape is worse than no metric.

CREATE OR REPLACE TABLE dq_results AS
WITH
dup_loans AS (
    SELECT loan_id, COUNT(*) AS n FROM raw_loans GROUP BY loan_id HAVING COUNT(*) > 1
),
dup_pays AS (
    SELECT loan_id, instalment_no, COUNT(*) AS n
    FROM raw_payments GROUP BY loan_id, instalment_no HAVING COUNT(*) > 1
),
first_loan AS (   -- one row per loan for date comparisons
    SELECT loan_id, MIN(origination_date) AS origination_date FROM raw_loans GROUP BY loan_id
)
SELECT 'Duplicate loan_id in loan tape' AS check_name, 'loans' AS table_name,
       COUNT(*) AS rows_affected, MIN(loan_id) AS example_id, 'High' AS severity,
       'Keep one row per loan_id; ask originator why the extract duplicates' AS action
FROM dup_loans
UNION ALL
SELECT 'Missing origination_date', 'loans', COUNT(*), MIN(loan_id), 'High',
       'Exclude from vintage and DPD metrics until originator supplies the date'
FROM raw_loans WHERE origination_date IS NULL
UNION ALL
SELECT 'Principal <= 0', 'loans', COUNT(*), MIN(loan_id), 'High',
       'Quarantine; likely sign error or reversal entry'
FROM raw_loans WHERE principal_usd <= 0
UNION ALL
SELECT 'Country does not match originator', 'loans', COUNT(*), MIN(loan_id), 'Medium',
       'Correct to originator country; confirm with originator'
FROM raw_loans WHERE country <> CASE LEFT(originator, 2) WHEN 'ID' THEN 'ID' WHEN 'PH' THEN 'PH' WHEN 'MN' THEN 'MN' END
UNION ALL
SELECT 'Duplicate payment record (same loan + instalment)', 'payments', COUNT(*), MIN(loan_id), 'High',
       'Count once; duplicates inflate collections and understate DPD'
FROM dup_pays
UNION ALL
SELECT 'Paid amount > 110% of amount due', 'payments', COUNT(*), MIN(loan_id), 'Medium',
       'Check for fees or mis-keying; principal metrics use the schedule, not the paid amount'
FROM raw_payments WHERE amount_paid_usd > 1.10 * amount_due_usd
UNION ALL
SELECT 'Payment dated before loan origination', 'payments', COUNT(*), MIN(p.loan_id), 'High',
       'Impossible date; treat as paid on due date and raise with originator'
FROM raw_payments p JOIN first_loan l USING (loan_id)
WHERE p.paid_date < l.origination_date
UNION ALL
SELECT 'Payment row with no matching loan', 'payments', COUNT(*), MIN(p.loan_id), 'High',
       'Orphan record; exclude and request mapping'
FROM raw_payments p LEFT JOIN first_loan l USING (loan_id)
WHERE l.loan_id IS NULL;
