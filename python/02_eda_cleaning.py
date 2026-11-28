"""
STEP 2 - EDA + Data Cleaning + Feature Engineering
===================================================
EDA = Exploratory Data Analysis = "look at the data before you trust it".

What this script does, in order:
  A. Data-quality report      -> how many nulls, duplicates, bad values?
  B. Clean customers          -> duplicates, text fixes, bad ages, outliers, missing values
  C. Clean loans              -> text fixes, missing interest rate, DPD buckets
  D. Clean transactions       -> duplicates, negative amounts, outlier FLAGS, night txns
  E. Build customer risk table-> debt-to-income, max DPD, risk score, risk category
  F. Save charts + clean CSVs -> data/clean/ (these go into MySQL in Step 3)

Run:  python python/02_eda_cleaning.py
"""
import numpy as np
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RAW, CLEAN, OUT = ROOT / "data" / "raw", ROOT / "data" / "clean", ROOT / "outputs"
CLEAN.mkdir(parents=True, exist_ok=True)
OUT.mkdir(parents=True, exist_ok=True)

customers = pd.read_csv(RAW / "customers.csv", parse_dates=["join_date"])
accounts = pd.read_csv(RAW / "accounts.csv", parse_dates=["open_date"])
loans = pd.read_csv(RAW / "loans.csv", parse_dates=["disbursal_date"])
txns = pd.read_csv(RAW / "transactions.csv", parse_dates=["txn_datetime"])

# =====================================================================
# A. DATA QUALITY REPORT  (always do this first!)
# =====================================================================
def quality_report(df, name):
    print(f"\n--- {name}: {df.shape[0]:,} rows x {df.shape[1]} cols ---")
    print(f"Duplicate rows : {df.duplicated().sum()}")
    nulls = df.isnull().sum()
    nulls = nulls[nulls > 0]
    print("Missing values :", {k: int(v) for k, v in nulls.items()} if len(nulls) else "none")

print("=" * 60, "\nA. DATA QUALITY REPORT (before cleaning)\n" + "=" * 60)
for n, d in [("customers", customers), ("accounts", accounts), ("loans", loans), ("transactions", txns)]:
    quality_report(d, n)

# =====================================================================
# B. CLEAN CUSTOMERS
# =====================================================================
print("\n" + "=" * 60 + "\nB. CLEANING CUSTOMERS\n" + "=" * 60)

# B1. Remove exact duplicate rows
before = len(customers)
customers = customers.drop_duplicates()
print(f"Removed {before - len(customers)} duplicate customers")

# B2. Fix text: '  mumbai  ' -> 'Mumbai'
customers["city"] = customers["city"].str.strip().str.title()

# B3. Impossible ages (must be 18-100) -> mark as missing, fill later
bad_age = ~customers["age"].between(18, 100)
print(f"Invalid ages found: {bad_age.sum()} -> set to NaN then imputed with median")
customers.loc[bad_age, "age"] = np.nan
customers["age"] = customers["age"].fillna(customers["age"].median()).astype(int)

# B4. Income outliers with the IQR rule
#     IQR = Q3 - Q1.  Anything above Q3 + 3*IQR is "extreme".
#     We CAP (clip) it instead of deleting the customer -> no data loss.
q1, q3 = customers["annual_income"].quantile([0.25, 0.75])
upper = q3 + 3 * (q3 - q1)
n_out = (customers["annual_income"] > upper).sum()
customers["annual_income"] = customers["annual_income"].clip(upper=upper)
print(f"Income outliers capped at Rs {upper:,.0f}: {n_out}")

# B5. Missing income -> fill with MEDIAN of the same employment type
#     (a student's income is very different from a businessman's,
#      so a group median is smarter than one overall number)
n_miss = customers["annual_income"].isna().sum()
customers["annual_income"] = customers.groupby("employment_type")["annual_income"] \
                                      .transform(lambda s: s.fillna(s.median()))
print(f"Missing income imputed (group median by employment type): {n_miss}")

# B6. Missing credit score -> median, and keep a flag so we know it was guessed
customers["credit_score_imputed"] = customers["credit_score"].isna().astype(int)
customers["credit_score"] = customers["credit_score"].fillna(customers["credit_score"].median()).astype(int)
print(f"Missing credit score imputed (median): {customers['credit_score_imputed'].sum()}")

# B7. New useful columns
customers["credit_band"] = pd.cut(customers["credit_score"],
                                  bins=[0, 599, 649, 699, 749, 900],
                                  labels=["Poor", "Fair", "Good", "Very Good", "Excellent"])
customers["age_group"] = pd.cut(customers["age"], bins=[17, 25, 35, 45, 60, 100],
                                labels=["18-25", "26-35", "36-45", "46-60", "60+"])

# =====================================================================
# C. CLEAN LOANS
# =====================================================================
print("\n" + "=" * 60 + "\nC. CLEANING LOANS\n" + "=" * 60)

# C1. 'HOME' / 'Home' / 'CREDIT CARD' -> one consistent spelling
customers_ids = set(customers["customer_id"])
loans["loan_type"] = loans["loan_type"].str.strip().str.title()
print("Loan types after fix:", sorted(loans["loan_type"].unique()))

# C2. Missing interest rate -> median rate of the SAME loan type
n_miss = loans["interest_rate"].isna().sum()
loans["interest_rate"] = loans.groupby("loan_type")["interest_rate"] \
                              .transform(lambda s: s.fillna(s.median()))
print(f"Missing interest rates imputed (median by loan type): {n_miss}")

# C3. DPD bucket = how late is the customer? (standard banking buckets)
#     DPD = Days Past Due. 90+ DPD = NPA (Non-Performing Asset) as per RBI.
loans["dpd_bucket"] = pd.cut(loans["days_past_due"], bins=[-1, 0, 30, 60, 89, 10_000],
                             labels=["Current", "1-30", "31-60", "61-89", "90+ (NPA)"])
loans["is_npa"] = (loans["days_past_due"] >= 90).astype(int)
print(loans["dpd_bucket"].value_counts().sort_index().to_string())

# C4. Validation: every loan must belong to a real customer (referential integrity)
orphans = ~loans["customer_id"].isin(customers_ids)
print(f"Orphan loans (no matching customer): {orphans.sum()}")
loans = loans[~orphans]

# =====================================================================
# D. CLEAN TRANSACTIONS
# =====================================================================
print("\n" + "=" * 60 + "\nD. CLEANING TRANSACTIONS\n" + "=" * 60)

before = len(txns)
txns = txns.drop_duplicates(subset="txn_id")          # txn_id must be unique
print(f"Removed {before - len(txns)} duplicate transactions")

neg = txns["amount"] <= 0                              # money amount can't be negative
print(f"Removed {neg.sum()} transactions with negative/zero amount (data errors)")
txns = txns[~neg]

txns["merchant_category"] = txns["merchant_category"].fillna("Unknown")

# D1. Outliers in transactions are NOT deleted - in banking a huge amount
#     might be FRAUD, which is exactly what we want to catch. So we FLAG them.
p99 = txns["amount"].quantile(0.99)
txns["is_high_value"] = (txns["amount"] > p99).astype(int)
print(f"High-value threshold (99th percentile): Rs {p99:,.0f} -> {txns['is_high_value'].sum()} flagged")

# D2. More simple risk flags
txns["txn_hour"] = txns["txn_datetime"].dt.hour
txns["is_night"] = txns["txn_hour"].between(0, 4).astype(int)             # 12am-5am
txns["is_risky_merchant"] = txns["merchant_category"].isin(["Gaming", "Crypto"]).astype(int)
txns["is_international"] = txns["is_international"].astype(int)
txns["risk_flag"] = ((txns["is_high_value"] + txns["is_night"]
                      + txns["is_risky_merchant"] + txns["is_international"]) >= 2).astype(int)
txns["txn_date"] = txns["txn_datetime"].dt.date
print(f"Transactions with 2+ risk signals (risk_flag=1): {txns['risk_flag'].sum()}")

# =====================================================================
# E. CUSTOMER RISK TABLE  (one row per customer)
# =====================================================================
print("\n" + "=" * 60 + "\nE. CUSTOMER RISK SCORE\n" + "=" * 60)

active = loans[loans["loan_status"] != "Closed"]
loan_agg = active.groupby("customer_id").agg(
    active_loans=("loan_id", "count"),
    total_outstanding=("outstanding_amount", "sum"),
    total_emi=("emi_amount", "sum"),
    max_dpd=("days_past_due", "max"),
).reset_index()

txn_agg = (txns.merge(accounts[["account_id", "customer_id"]], on="account_id")
               .groupby("customer_id")
               .agg(flagged_txns=("risk_flag", "sum")).reset_index())

risk = (customers[["customer_id", "annual_income", "credit_score"]]
        .merge(loan_agg, on="customer_id", how="left")
        .merge(txn_agg, on="customer_id", how="left")
        .fillna(0))

# Debt-to-Income ratio (DTI) = monthly EMI / monthly income.  > 50% is dangerous.
risk["dti_ratio"] = (risk["total_emi"] / (risk["annual_income"] / 12)).round(3)

# Simple, explainable rule-based score (0-100). Higher = riskier.
risk["risk_score"] = (
      np.select([risk["credit_score"] < 600, risk["credit_score"] < 650], [30, 15], 0)
    + np.select([risk["dti_ratio"] > 0.5, risk["dti_ratio"] > 0.35], [25, 10], 0)
    + np.select([risk["max_dpd"] >= 90, risk["max_dpd"] >= 30, risk["max_dpd"] > 0], [35, 20, 5], 0)
    + np.where(risk["flagged_txns"] > 0, 10, 0)
)
risk["risk_category"] = pd.cut(risk["risk_score"], bins=[-1, 24, 49, 100],
                               labels=["Low", "Medium", "High"])
for c in ["active_loans", "max_dpd", "flagged_txns"]:
    risk[c] = risk[c].astype(int)
risk = risk[["customer_id", "active_loans", "total_outstanding", "total_emi",
             "dti_ratio", "max_dpd", "flagged_txns", "risk_score", "risk_category"]]
print(risk["risk_category"].value_counts().to_string())

# =====================================================================
# F. CHARTS + SAVE
# =====================================================================
fig, ax = plt.subplots(2, 2, figsize=(12, 8))
customers["credit_score"].plot.hist(bins=30, ax=ax[0, 0], color="#2E6FBA", title="Credit score distribution")
loans["dpd_bucket"].value_counts().sort_index().plot.bar(ax=ax[0, 1], color="#D9534F", title="Loans by DPD bucket")
np.log10(txns["amount"]).plot.hist(bins=40, ax=ax[1, 0], color="#5CB85C",
                                   title="Transaction amount (log10 scale)")
risk["risk_category"].value_counts().reindex(["Low", "Medium", "High"]).plot.bar(
    ax=ax[1, 1], color=["#5CB85C", "#F0AD4E", "#D9534F"], title="Customers by risk category")
plt.tight_layout()
plt.savefig(OUT / "eda_charts.png", dpi=110)

customers.to_csv(CLEAN / "customers_clean.csv", index=False, lineterminator="\n")
accounts.to_csv(CLEAN / "accounts_clean.csv", index=False, lineterminator="\n")
loans.to_csv(CLEAN / "loans_clean.csv", index=False, lineterminator="\n")
txns.drop(columns=["txn_datetime"]).assign(txn_datetime=txns["txn_datetime"].dt.strftime("%Y-%m-%d %H:%M:%S")) \
    .to_csv(CLEAN / "transactions_clean.csv", index=False, lineterminator="\n")
risk.to_csv(CLEAN / "customer_risk.csv", index=False, lineterminator="\n")

print("\n" + "=" * 60 + "\nAFTER CLEANING\n" + "=" * 60)
for n, d in [("customers", customers), ("loans", loans), ("transactions", txns), ("customer_risk", risk)]:
    quality_report(d, n)
print(f"\nClean files saved to {CLEAN}\nChart saved to {OUT / 'eda_charts.png'}")
