"""
STEP 1 - Create a sample (fake) banking dataset
================================================
Real bank data is private, so we generate realistic fake data.
We also add some MESSY problems on purpose (missing values, duplicates,
typos, crazy outliers) so that Step 2 has something real to clean.

Output: 4 CSV files in data/raw/
    customers.csv     -> who the customer is
    accounts.csv      -> their bank accounts
    loans.csv         -> loans they have taken
    transactions.csv  -> money going in/out of accounts

Run:  python python/01_generate_data.py
"""
import numpy as np
import pandas as pd
from pathlib import Path

np.random.seed(42)                      # same "random" data every time
RAW = Path(__file__).resolve().parents[1] / "data" / "raw"
RAW.mkdir(parents=True, exist_ok=True)

N_CUSTOMERS = 5000
N_LOANS = 4000
N_TXNS = 60000

# ------------------------------------------------------------------
# 1. CUSTOMERS
# ------------------------------------------------------------------
cities = {
    "Mumbai": "West", "Pune": "West", "Ahmedabad": "West",
    "Delhi": "North", "Lucknow": "North", "Jaipur": "North",
    "Bengaluru": "South", "Chennai": "South", "Hyderabad": "South",
    "Kolkata": "East", "Patna": "East", "Bhubaneswar": "East",
}
city_list = list(cities.keys())

customer_ids = [f"C{str(i).zfill(5)}" for i in range(1, N_CUSTOMERS + 1)]
city_col = np.random.choice(city_list, N_CUSTOMERS)
employment = np.random.choice(["Salaried", "Self-Employed", "Business", "Student", "Retired"],
                              N_CUSTOMERS, p=[0.5, 0.2, 0.15, 0.08, 0.07])
age = np.random.randint(21, 70, N_CUSTOMERS)
income = np.round(np.random.lognormal(mean=13.2, sigma=0.5, size=N_CUSTOMERS), -3)  # yearly, ~5-6 lakh median
credit_score = np.clip(np.random.normal(700, 70, N_CUSTOMERS), 300, 900).round()

customers = pd.DataFrame({
    "customer_id": customer_ids,
    "gender": np.random.choice(["Male", "Female"], N_CUSTOMERS),
    "age": age,
    "city": city_col,
    "region": [cities[c] for c in city_col],
    "employment_type": employment,
    "annual_income": income,
    "credit_score": credit_score,
    "join_date": pd.to_datetime("2018-01-01")
                 + pd.to_timedelta(np.random.randint(0, 2700, N_CUSTOMERS), unit="D"),
})

# --- add mess to customers ---
idx = np.random.choice(N_CUSTOMERS, 300, replace=False)
customers.loc[idx, "annual_income"] = np.nan                       # missing income
idx = np.random.choice(N_CUSTOMERS, 250, replace=False)
customers.loc[idx, "credit_score"] = np.nan                        # missing credit score
idx = np.random.choice(N_CUSTOMERS, 200, replace=False)
customers.loc[idx, "city"] = customers.loc[idx, "city"].str.lower() + "  "   # bad text format
idx = np.random.choice(N_CUSTOMERS, 15, replace=False)
customers.loc[idx, "age"] = np.random.choice([-5, 0, 150, 199], 15)          # impossible ages
idx = np.random.choice(N_CUSTOMERS, 20, replace=False)
customers.loc[idx, "annual_income"] = customers.loc[idx, "annual_income"] * 100  # typo outliers
customers = pd.concat([customers, customers.sample(60, random_state=1)])     # duplicate rows

# ------------------------------------------------------------------
# 2. ACCOUNTS (every customer has 1, some have 2)
# ------------------------------------------------------------------
acc_customers = customer_ids + list(np.random.choice(customer_ids, 1200, replace=False))
n_acc = len(acc_customers)
accounts = pd.DataFrame({
    "account_id": [f"A{str(i).zfill(6)}" for i in range(1, n_acc + 1)],
    "customer_id": acc_customers,
    "account_type": np.random.choice(["Savings", "Current", "Salary"], n_acc, p=[0.6, 0.2, 0.2]),
    "branch": np.random.choice([f"BR{str(i).zfill(3)}" for i in range(1, 41)], n_acc),
    "open_date": pd.to_datetime("2018-01-01")
                 + pd.to_timedelta(np.random.randint(0, 2700, n_acc), unit="D"),
    "current_balance": np.round(np.random.lognormal(11, 1.2, n_acc), 2),
    "status": np.random.choice(["Active", "Dormant", "Closed"], n_acc, p=[0.85, 0.1, 0.05]),
})

# ------------------------------------------------------------------
# 3. LOANS
# ------------------------------------------------------------------
loan_types = {  # type: (min amount, max amount, interest rate, max tenure months)
    "Home":        (1_000_000, 8_000_000, 8.5, 240),
    "Personal":    (50_000, 1_500_000, 13.5, 60),
    "Auto":        (300_000, 1_500_000, 9.5, 84),
    "Education":   (200_000, 2_000_000, 10.0, 120),
    "Credit Card": (20_000, 300_000, 36.0, 12),
}
lt = np.random.choice(list(loan_types), N_LOANS, p=[0.2, 0.35, 0.2, 0.1, 0.15])
loan_cust = np.random.choice(customer_ids, N_LOANS)
# Loan size depends on income (banks don't give a Rs 80 lakh loan to a student!)
inc_lookup = customers.drop_duplicates("customer_id").set_index("customer_id")["annual_income"].fillna(500_000)
multiplier = {"Home": (2.5, 5), "Personal": (0.2, 0.8), "Auto": (0.4, 1.0),
              "Education": (0.3, 1.2), "Credit Card": (0.03, 0.15)}   # x annual income
amount = [int(np.clip(inc_lookup[c] * np.random.uniform(*multiplier[t]),
                      loan_types[t][0], loan_types[t][1]))
          for c, t in zip(loan_cust, lt)]
rate = [round(loan_types[t][2] + np.random.uniform(-1, 2), 2) for t in lt]
tenure_options = {"Home": [120, 180, 240], "Personal": [24, 36, 48, 60], "Auto": [36, 60, 84],
                  "Education": [60, 84, 120], "Credit Card": [12]}
tenure = [int(np.random.choice(tenure_options[t])) for t in lt]


def emi(p, r_annual, n):
    """Standard EMI formula: P*r*(1+r)^n / ((1+r)^n - 1)"""
    r = r_annual / 12 / 100
    return round(p * r * (1 + r) ** n / ((1 + r) ** n - 1), 2)


# Riskier customers (low credit score) are more likely to pay late
cs_lookup = customers.drop_duplicates("customer_id").set_index("customer_id")["credit_score"].fillna(700)
cs = cs_lookup.loc[loan_cust].values
p_late = np.clip((750 - cs) / 400, 0.03, 0.6)          # lower score -> higher chance of being late
is_late = np.random.rand(N_LOANS) < p_late
dpd = np.where(is_late, np.random.choice([15, 30, 45, 60, 75, 90, 120, 180], N_LOANS,
                                         p=[0.22, 0.18, 0.14, 0.12, 0.1, 0.1, 0.09, 0.05]), 0)

loans = pd.DataFrame({
    "loan_id": [f"L{str(i).zfill(5)}" for i in range(1, N_LOANS + 1)],
    "customer_id": loan_cust,
    "loan_type": lt,
    "loan_amount": amount,
    "interest_rate": rate,
    "tenure_months": tenure,
    "emi_amount": [emi(p, r, n) for p, r, n in zip(amount, rate, tenure)],
    "disbursal_date": pd.to_datetime("2019-01-01")
                      + pd.to_timedelta(np.random.randint(0, 2300, N_LOANS), unit="D"),
    "days_past_due": dpd,
})
loans["outstanding_amount"] = np.round(loans["loan_amount"] * np.random.uniform(0.1, 0.95, N_LOANS), 2)
loans["loan_status"] = np.where(loans["days_past_due"] >= 90, "Default",
                       np.random.choice(["Active", "Closed"], N_LOANS, p=[0.8, 0.2]))
loans.loc[loans["loan_status"] == "Closed", ["outstanding_amount", "days_past_due"]] = 0

# --- add mess to loans ---
idx = np.random.choice(N_LOANS, 120, replace=False)
loans.loc[idx, "interest_rate"] = np.nan                            # missing rate
idx = np.random.choice(N_LOANS, 40, replace=False)
loans.loc[idx, "loan_type"] = loans.loc[idx, "loan_type"].str.upper()  # 'HOME' vs 'Home'

# ------------------------------------------------------------------
# 4. TRANSACTIONS
# ------------------------------------------------------------------
acc_ids = accounts["account_id"].values
txn_dates = (pd.to_datetime("2025-01-01")
             + pd.to_timedelta(np.random.randint(0, 540, N_TXNS), unit="D")
             + pd.to_timedelta(np.random.randint(0, 24 * 60, N_TXNS), unit="m"))
channel = np.random.choice(["UPI", "Debit Card", "NetBanking", "ATM", "Branch"], N_TXNS,
                           p=[0.5, 0.2, 0.15, 0.1, 0.05])
txns = pd.DataFrame({
    "txn_id": [f"T{str(i).zfill(7)}" for i in range(1, N_TXNS + 1)],
    "account_id": np.random.choice(acc_ids, N_TXNS),
    "txn_datetime": txn_dates,
    "txn_type": np.random.choice(["Debit", "Credit"], N_TXNS, p=[0.65, 0.35]),
    "channel": channel,
    "merchant_category": np.random.choice(
        ["Grocery", "Fuel", "Shopping", "Travel", "Bills", "Food", "Transfer", "Gaming", "Crypto"],
        N_TXNS, p=[0.2, 0.1, 0.15, 0.08, 0.15, 0.12, 0.15, 0.03, 0.02]),
    "amount": np.round(np.random.lognormal(7.5, 1.3, N_TXNS), 2),
    "is_international": np.random.rand(N_TXNS) < 0.02,
})

# --- add mess to transactions ---
idx = np.random.choice(N_TXNS, 40, replace=False)
txns.loc[idx, "amount"] = txns.loc[idx, "amount"] * 500             # suspicious huge amounts
idx = np.random.choice(N_TXNS, 30, replace=False)
txns.loc[idx, "amount"] = -txns.loc[idx, "amount"]                  # negative amount = data error
idx = np.random.choice(N_TXNS, 400, replace=False)
txns.loc[idx, "merchant_category"] = np.nan                         # missing category
txns = pd.concat([txns, txns.sample(300, random_state=2)])          # duplicate rows

# ------------------------------------------------------------------
# SAVE
# ------------------------------------------------------------------
customers.to_csv(RAW / "customers.csv", index=False, lineterminator="\n")
accounts.to_csv(RAW / "accounts.csv", index=False, lineterminator="\n")
loans.to_csv(RAW / "loans.csv", index=False, lineterminator="\n")
txns.to_csv(RAW / "transactions.csv", index=False, lineterminator="\n")

for name, df in [("customers", customers), ("accounts", accounts),
                 ("loans", loans), ("transactions", txns)]:
    print(f"{name:13s}: {len(df):>6,} rows, {df.shape[1]} columns")
print(f"Saved to {RAW}")
