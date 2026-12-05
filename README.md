# Emerging Asia Credit Monitor

A practice version of the weekly credit monitoring done by a private credit fund that lends to fintech originators in Southeast and Central Asia.

**The loan data is simulated.** The three originators (ID-A Indonesia consumer app loans, PH-B Philippines MSME working capital, MN-C Mongolia consumer instalment loans) are fictional. Their risk levels are loosely calibrated to real 2026 public data, for example Indonesia's P2P 90-day default rate (TWP90), which rose from 4.38% in January to 5.36% in September 2026 (OJK).

## What it does

| Step | File | What it shows |
|---|---|---|
| Generate loan tape | `credit_monitor/generate_loan_book.py` | 17,000+ loans, 93,000+ instalments, bank deposits, with data errors injected on purpose |
| Load | `credit_monitor/sql/01_load_raw.sql` | Raw files as received, weekly reporting calendar |
| Data quality | `credit_monitor/sql/02_data_quality.sql` | Duplicates, missing dates, impossible values, orphan payments |
| Clean | `credit_monitor/sql/03_clean.sql` | Every fix maps to a data-quality check |
| Snapshot | `credit_monitor/sql/04_weekly_snapshot.sql` | Outstanding principal and days past due for every loan, every week |
| Weekly health | `credit_monitor/sql/05_weekly_health.sql` | PAR1/30/90, collections, 4-week collection efficiency, write-offs |
| Vintages | `credit_monitor/sql/06_vintage.sql` | Cumulative 90+ default rate by cohort and months on book |
| Roll rates | `credit_monitor/sql/07_roll_rates.sql` | Month-on-month movement between DPD buckets |
| Bank reconciliation | `credit_monitor/sql/08_bank_recon.sql` | Reported collections vs cash in the collection account |

## See the results without running anything

The report tables are in `credit_monitor/data/output/` (CSV): `weekly_health.csv`, `vintage_90plus.csv`, `roll_rates.csv`, `bank_recon.csv`, `dq_results.csv`. The spreadsheet `Emerging Asia Credit Monitor.xlsx` (top level of this repo) shows the latest 13 weeks with covenant and reconciliation flags. Raw files are not committed; the generator recreates them exactly (fixed random seed).

## Run it

```powershell
cd credit_monitor
python -m venv .venv                    # once: private environment for this project
.\.venv\Scripts\python -m pip install -r requirements.txt
.\.venv\Scripts\python generate_loan_book.py   # writes data/raw/
.\.venv\Scripts\python run_pipeline.py         # runs sql/ in order, writes data/output/
```

## Definitions

- **DPD**: days since the oldest instalment that was due and is still unpaid.
- **PAR30**: outstanding principal of loans 30+ DPD divided by total active outstanding.
- **Written off**: 180+ DPD; removed from the active book.
- **Collection efficiency (4w)**: cash collected over the last 4 weeks divided by amounts due in those weeks.
- **Vintage 90+ rate**: share of a cohort's disbursed principal that has ever reached 90 DPD by a given month on book.

## Known limitations of the simulation

- **No cures after 60 DPD.** A late borrower in the simulation pays at most 61 days late, and a defaulted loan never pays again. So in `roll_rates` 100% of the 60-89 DPD balance rolls to 90+. Real portfolios show some cures and partial recoveries from 60+ DPD; a real monitoring job would track recovery rates on written-off loans as well.
- **Fixed USD amounts.** All loans are in USD equivalents; real originator tapes come in IDR, PHP or MNT and need FX conversion at a stated rate and date.
- **Instalment-level payments only.** Each payment settles exactly one instalment. Real tapes include partial payments, fees and payment allocation rules (fees, then interest, then principal), which change the DPD calculation.
- **Covenant limits are illustrative**, not taken from any real facility agreement.

## Findings in the simulated book (week ending 29 Nov 2026)

1. ID-A has breached a 9% PAR30 covenant since late October; PAR90 rose from 2.4% to 4.4%.
2. ID-A's April 2026 cohort reached 4.8% cumulative 90+ by month 6, against about 2.3% to 3.4% for most earlier cohorts.
3. ID-A bank deposits run about USD 8,000 (16% of a week's collections) below reported collections since mid-November.
4. MN-C received a USD 25,000 deposit that matches no loan repayment.
5. PH-B is missing one day of deposits (14 Oct), while its credit quality is stable.
