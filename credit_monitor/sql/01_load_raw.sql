-- 01  Load the raw files exactly as the originators sent them.
-- Nothing is fixed here, so the data-quality checks see the original problems.

CREATE OR REPLACE TABLE raw_loans AS
SELECT * FROM read_csv_auto('data/raw/loans.csv', header = TRUE);

CREATE OR REPLACE TABLE raw_payments AS
SELECT * FROM read_csv_auto('data/raw/payments.csv', header = TRUE);

CREATE OR REPLACE TABLE raw_bank_deposits AS
SELECT * FROM read_csv_auto('data/raw/bank_deposits.csv', header = TRUE);

-- Reporting calendar: one row per week, weeks end on Sunday.
CREATE OR REPLACE TABLE calendar_weeks AS
SELECT CAST(d AS DATE) AS week_end,
       CAST(d - INTERVAL 6 DAY AS DATE) AS week_start
FROM generate_series(DATE '2025-01-05', DATE '2026-11-29', INTERVAL 7 DAY) AS t(d);
