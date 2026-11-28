# Power BI – Step-by-step build guide

You need **Power BI Desktop** (free, Windows) and the **MySQL Connector/NET**
(free download from MySQL – Power BI needs it to talk to MySQL).

> No MySQL? You can still build everything: Get Data → **Text/CSV** and load
> `data/clean/customers_clean.csv` + `customer_risk.csv` (merge them on
> `customer_id` in Power Query), `loans_clean.csv`, `transactions_clean.csv`.
> For the transactions table, add `customer_id` by merging with `accounts_clean.csv`.

---

## 1. Connect to MySQL (≈5 min)

1. Home → **Get Data** → **MySQL database**
2. Server: `localhost`  Database: `bank_risk` → sign in with your MySQL user
3. Tick the 3 views: `vw_customer_360`, `vw_loan_portfolio`, `vw_transactions` → **Load**
4. Mode: choose **Import** (data copied into Power BI, very fast).
   *DirectQuery* = queries MySQL live each time (always fresh, but slower).
5. Rename the tables (double-click): **Customers**, **Loans**, **Transactions**

## 2. Data model (Model view, left sidebar, 3rd icon)

Create the Date table using the first formula in `dax_measures.dax`
(Modeling → New table), then **Mark as date table**.

Drag to create these relationships:

| From (one side "1") | To (many side "*") | Active? |
|---|---|---|
| Customers[customer_id] | Loans[customer_id] | Yes |
| Customers[customer_id] | Transactions[customer_id] | Yes |
| Date[Date] | Transactions[txn_date] | Yes |
| Date[Date] | Loans[disbursal_date] | **No** (inactive – used by USERELATIONSHIP) |

This is a **star schema**: Customers and Date in the middle (dimensions),
Loans and Transactions around them (facts). Filters flow from the "1" side to
the "*" side, so picking a region in a slicer filters loans and transactions too.

## 3. Add the measures

Paste each measure from `dax_measures.dax`. Set formats:
`Gross NPA %`, `NPA Rate %`, `High Risk %`, `Flagged Txn %`, `Delinquency Rate %`,
`Weighted Avg Interest Rate`, `Txn Value MoM %` → **Percentage**, 2 decimals.
Money measures → Currency ₹, display units = Crores/Lakhs or "Auto".

## 4. Build the pages

### Page 1 – Executive Overview
- **Cards** (top row): Total Disbursed, Total Outstanding, Gross NPA %, High Risk Customers, Flagged Txn %
- **Slicers**: Customers[region], Loans[loan_type], Date[Year]
- **Clustered column**: Gross NPA % by Customers[region] → Data colors → fx → Field value → `NPA Colour`
- **Donut**: Total Customers by Customers[risk_category]
- **Line chart**: Total Txn Value by Date[Year-Month]
- Title text box → fx → `Dashboard Title`

### Page 2 – Loan Portfolio & NPA (the **drilldown** page)
- **Column chart** with a hierarchy on the X-axis: Customers[region] → Customers[city]
  (drag both fields into X-axis). Turn on the **⬇ drill-down arrow** on the visual:
  click a region bar → it opens the cities inside that region.
- **Matrix**: rows = Loans[loan_type], columns = Loans[dpd_bucket], values = Total Loans
  (this is the classic "DPD bucket matrix" banks use)
- **Bar**: `NPA Rate %` by Customers[credit_band] (proves low score → more defaults)
- **Line**: `Disbursed (by Disbursal Date)` by Date[Year]

### Page 3 – Customer Risk
- **Table**: customer_id, region, credit_score, dti_ratio, max_dpd, risk_score, `Risk Flag Icon`
  - Conditional formatting on risk_score → Background color → gradient green→red
  - Conditional formatting on max_dpd → Icons
- **Scatter**: X = credit_score, Y = dti_ratio, Legend = risk_category
  (shows that low score + high DTI = high risk)
- Cards: Avg Credit Score, Avg DTI Ratio, High Risk Exposure

### Page 4 – Transaction Monitoring
- Cards: Txn Count, Flagged Txns, Flagged Txn Value
- **Column**: Flagged Txns by Transactions[txn_hour] (night spike shows up)
- **Bar**: Flagged Txns by merchant_category
- **Table**: flagged transactions only (visual filter risk_flag = 1)

### Drill-through page – Customer Detail
- New page → in the Visualizations pane, drop `Customers[customer_id]` into **Drill through**
- Add cards + a table of that customer's loans and transactions
- Now on any page: right-click a customer → **Drill through → Customer Detail**

## 5. Row-Level Security (RLS)

1. Modeling → **Manage roles** → New role `North_Manager` → table Customers → `[region] = "North"`.
   Repeat for South / East / West.
2. Test it: Modeling → **View as** → tick `North_Manager` → every visual now shows only North.
3. Publish (Home → Publish → My workspace).
4. In Power BI Service: dataset → ⋯ → **Security** → add each manager's email to their role.
5. Dynamic version (one role for all): see the bottom of `dax_measures.dax`.

## 6. Publish + scheduled refresh

- Home → **Publish** → workspace.
- MySQL runs on your laptop, so the Service needs an **On-premises data gateway**
  (free install) to reach it. Then dataset settings → **Scheduled refresh** → daily.
- Data refresh chain: new CSV → Python cleaning → MySQL staging →
  `CALL sp_refresh_bank_data()` → Power BI scheduled refresh picks up the views.

## 7. Check your numbers (they should match these)

| Measure | Expected value |
|---|---|
| Total Loans | 4,000 |
| Total Disbursed | ≈ ₹280.5 Cr |
| Total Outstanding | ≈ ₹114.5 Cr |
| Gross NPA % | ≈ 4.87% |
| NPA Loan Count | 148 |
| Weighted Avg Interest Rate | ≈ 10.37% |
| High Risk Customers | 183 (3.66%) |
| Avg Credit Score | ≈ 701 |
| Txn Count | 59,970 |
| Flagged Txns | 1,010 (1.68%) |
| Gross NPA % – South | ≈ 7.37% (highest region) |
| NPA Rate % – "Poor" credit band | ≈ 12% vs < 1% for "Excellent" |
