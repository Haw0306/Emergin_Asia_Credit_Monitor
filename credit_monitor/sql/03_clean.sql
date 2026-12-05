-- 03  Build clean tables. Every fix here matches an action in dq_results.

CREATE OR REPLACE TABLE loans AS
SELECT DISTINCT ON (loan_id)
       loan_id,
       originator,
       LEFT(originator, 2)               AS country,       -- fix wrong country codes
       product,
       CAST(origination_date AS DATE)    AS origination_date,
       principal_usd,
       tenor_months,
       apr,
       instalment_usd
FROM raw_loans
WHERE origination_date IS NOT NULL       -- quarantined: missing date
  AND principal_usd > 0                  -- quarantined: bad principal
ORDER BY loan_id;

CREATE OR REPLACE TABLE payments AS
SELECT DISTINCT ON (p.loan_id, p.instalment_no)
       p.loan_id,
       p.instalment_no,
       CAST(p.due_date AS DATE)          AS due_date,
       p.amount_due_usd,
       p.principal_component_usd,
       CASE WHEN p.paid_date < l.origination_date THEN CAST(p.due_date AS DATE)
            ELSE CAST(p.paid_date AS DATE) END                      AS paid_date,
       LEAST(p.amount_paid_usd, p.amount_due_usd)                    AS amount_paid_usd,  -- cap overpayments
       (p.paid_date < l.origination_date)                            AS flag_date_fixed,
       (p.amount_paid_usd > 1.10 * p.amount_due_usd)                 AS flag_overpaid
FROM raw_payments p
JOIN loans l USING (loan_id)             -- drops orphans and quarantined loans
ORDER BY p.loan_id, p.instalment_no;

CREATE OR REPLACE TABLE bank_deposits AS
SELECT originator, CAST(value_date AS DATE) AS value_date, amount_usd, bank_ref
FROM raw_bank_deposits;
