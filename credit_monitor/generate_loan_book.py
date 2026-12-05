"""
Simulated loan book for three FICTIONAL fintech originators.

Purpose: practise the weekly credit-monitoring work of a private credit fund
(DPD buckets, PAR, vintages, roll rates, bank reconciliation, data quality).
None of these originators, loans or bank records are real. Risk levels are
loosely calibrated to public 2026 market data (see Market_Credit tab):
  - Indonesia P2P TWP90 rose from 4.38% (Jan 2026) to 5.36% (Sep 2026)
  - Philippine bank NPLs 3.3-3.4%, credit cards 5.3% (Jun 2026)
  - Mongolia bank NPL ~5%, NBFI NPL 8.4% (2025)

Outputs (data/raw/): loans.csv, payments.csv, bank_deposits.csv
Data quality problems are injected on purpose so the SQL checks find them.
"""
import numpy as np
import pandas as pd
from pathlib import Path

RNG = np.random.default_rng(20261205)
OUT = Path(__file__).parent / "data" / "raw"
OUT.mkdir(parents=True, exist_ok=True)

AS_OF = pd.Timestamp("2026-11-29")          # last full reporting week (Sunday)
FIRST_COHORT = pd.Timestamp("2025-01-01")
LAST_COHORT = pd.Timestamp("2026-11-01")

ORIGINATORS = {
    # code: country, product, tenors, tenor probs, median ticket USD, sigma,
    #       APR, first-month volume, monthly growth, late-cure prob
    "ID-A": dict(country="ID", product="Consumer cash loan (app)", tenors=[3, 6], tp=[0.6, 0.4],
                 ticket=300, sigma=0.45, apr=0.48, vol=350, growth=0.025, late=0.07),
    "PH-B": dict(country="PH", product="MSME working capital", tenors=[6, 9, 12], tp=[0.3, 0.3, 0.4],
                 ticket=6000, sigma=0.55, apr=0.30, vol=60, growth=0.020, late=0.05),
    "MN-C": dict(country="MN", product="Consumer instalment loan", tenors=[3, 6, 12], tp=[0.3, 0.4, 0.3],
                 ticket=600, sigma=0.50, apr=0.36, vol=150, growth=0.030, late=0.08),
}


def default_hazard(org: str, due: pd.Timestamp) -> float:
    """Probability that a still-performing loan stops paying at this instalment."""
    m = (due.year - 2025) * 12 + due.month          # 1 = Jan 2025
    if org == "ID-A":
        base = 0.010
        # stress from Jun 2026 (m=18), mirroring the Indonesian TWP90 trend
        if m >= 18:
            base += min(0.022, 0.0045 * (m - 17))
        return base
    if org == "PH-B":
        base = 0.0055
        if 16 <= m <= 17:                          # Apr-May 2026 rate-hike bump
            base += 0.003
        if m >= 20:                                # Aug 2026 onward, more hikes
            base += 0.0015
        return base
    if org == "MN-C":
        base = 0.013
        if m >= 20:                                # Aug 2026 policy-rate hike
            base += 0.004
        return base
    raise ValueError(org)


def annuity(principal, monthly_rate, n):
    return principal * monthly_rate / (1 - (1 + monthly_rate) ** -n)


loans, pays = [], []
loan_seq = 0
cohorts = pd.date_range(FIRST_COHORT, LAST_COHORT, freq="MS")

for org, p in ORIGINATORS.items():
    r = p["apr"] / 12
    for i, cohort in enumerate(cohorts):
        n_loans = RNG.poisson(p["vol"] * (1 + p["growth"]) ** i)
        days_in_month = cohort.days_in_month
        for _ in range(n_loans):
            loan_seq += 1
            loan_id = f"{org}-{loan_seq:06d}"
            orig = cohort + pd.Timedelta(days=int(RNG.integers(0, days_in_month)))
            if orig > AS_OF:
                continue
            tenor = int(RNG.choice(p["tenors"], p=p["tp"]))
            principal = round(float(p["ticket"] * RNG.lognormal(0, p["sigma"])), 2)
            inst = annuity(principal, r, tenor)
            loans.append(dict(loan_id=loan_id, originator=org, country=p["country"],
                              product=p["product"], origination_date=orig.date(),
                              principal_usd=principal, tenor_months=tenor,
                              apr=p["apr"], instalment_usd=round(inst, 2)))
            bal = principal
            defaulted = False
            prepay_at = tenor + 1
            if RNG.random() < 0.06:                    # 6% prepay early
                prepay_at = int(RNG.integers(2, tenor + 1)) if tenor > 2 else tenor + 1
            for k in range(1, tenor + 1):
                due = orig + pd.DateOffset(months=k)
                interest = bal * r
                princ_comp = inst - interest
                if k == prepay_at and not defaulted:
                    princ_comp = bal                   # pays off remaining principal
                    amount_due = round(bal + interest, 2)
                else:
                    amount_due = round(inst, 2)
                if not defaulted and RNG.random() < default_hazard(org, due):
                    defaulted = True
                if defaulted:
                    paid_date, paid = None, None
                else:
                    if RNG.random() < p["late"]:
                        lag = int(RNG.integers(31, 62))  # late, then cures
                    else:
                        lag = int(RNG.integers(-3, 11))
                    paid_date = (due + pd.Timedelta(days=lag))
                    paid = amount_due
                    if paid_date > AS_OF:
                        paid_date, paid = None, None
                pays.append(dict(loan_id=loan_id, instalment_no=k, due_date=due.date(),
                                 amount_due_usd=amount_due,
                                 principal_component_usd=round(princ_comp, 2),
                                 paid_date=paid_date.date() if paid_date is not None else None,
                                 amount_paid_usd=paid))
                bal -= princ_comp
                if k == prepay_at and not defaulted:
                    break

loans = pd.DataFrame(loans)
pays = pd.DataFrame(pays)

# ---------- Bank statement: deposits into each originator's collection account ----------
pp = pays.dropna(subset=["paid_date"]).copy()
pp["paid_date"] = pd.to_datetime(pp["paid_date"])
pp["originator"] = pp["loan_id"].str[:4]
# settlement lag: most payments clear in 0-2 days, some cross the week boundary
pp["value_date"] = pp["paid_date"] + pd.to_timedelta(RNG.choice([0, 1, 2, 3], size=len(pp),
                                                                 p=[0.75, 0.20, 0.04, 0.01]), unit="D")
dep = (pp.groupby(["originator", "value_date"], as_index=False)["amount_paid_usd"].sum()
         .rename(columns={"amount_paid_usd": "amount_usd"}))
dep = dep[dep["value_date"] <= AS_OF]
# Injected recon breaks (the analyst should find these):
#  1) ID-A: collections reported but ~6% of cash missing for two weeks in Nov 2026
mask = (dep["originator"] == "ID-A") & dep["value_date"].between("2026-11-09", "2026-11-22")
dep.loc[mask, "amount_usd"] *= 0.94
#  2) PH-B: one deposit day missing in Oct 2026 (bank file gap)
dep = dep[~((dep["originator"] == "PH-B") & (dep["value_date"] == pd.Timestamp("2026-10-14")))]
#  3) MN-C: a non-loan deposit (e.g. equity injection) lands in the collection account
dep = pd.concat([dep, pd.DataFrame([dict(originator="MN-C", value_date=pd.Timestamp("2026-11-03"),
                                         amount_usd=25000.00)])])
dep["amount_usd"] = dep["amount_usd"].round(2)
dep["bank_ref"] = [f"TRX{n:08d}" for n in range(1, len(dep) + 1)]
dep["value_date"] = dep["value_date"].dt.date

# ---------- Inject data-quality problems into the raw loan tape ----------
dq = loans.copy()
dup = dq.sample(5, random_state=1)                                  # duplicate rows
dq = pd.concat([dq, dup])
idx = dq.sample(3, random_state=2).index
dq.loc[idx, "origination_date"] = None                              # missing dates
idx = dq[dq.originator == "PH-B"].sample(1, random_state=3).index
dq.loc[idx, "principal_usd"] *= -1                                  # negative principal
idx = dq[dq.originator == "ID-A"].sample(2, random_state=4).index
dq.loc[idx, "country"] = "PH"                                       # wrong country code

pq = pays.copy()
idx = pq.dropna(subset=["paid_date"]).sample(6, random_state=5).index
pq.loc[idx, "amount_paid_usd"] = (pq.loc[idx, "amount_due_usd"] * 1.5).round(2)   # overpayment
first = pq[pq.instalment_no == 1].dropna(subset=["paid_date"]).sample(4, random_state=6).index
pq.loc[first, "paid_date"] = (pd.to_datetime(pq.loc[first, "due_date"]) - pd.Timedelta(days=60)).dt.date  # paid before origination
dup_p = pq.dropna(subset=["paid_date"]).sample(8, random_state=7)  # duplicated payment records
pq = pd.concat([pq, dup_p])

dq.to_csv(OUT / "loans.csv", index=False)
pq.to_csv(OUT / "payments.csv", index=False)
dep.to_csv(OUT / "bank_deposits.csv", index=False)
print(f"loans: {len(dq):,}  payments: {len(pq):,}  bank deposits: {len(dep):,}")
