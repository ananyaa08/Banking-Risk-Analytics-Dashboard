-- =====================================================================
-- STEP 3e : VIEWS FOR POWER BI  +  ANALYSIS QUERIES (interview practice)
-- =====================================================================
-- A VIEW is a saved SELECT query that behaves like a table.
-- Power BI connects to these views, so the joins/logic live in ONE place
-- (MySQL) instead of being repeated inside the dashboard.
-- =====================================================================
USE bank_risk;

-- ---------------------------------------------------------------------
-- VIEW 1: Loan portfolio with customer details
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_loan_portfolio AS
SELECT
    l.loan_id, l.customer_id, l.loan_type, l.loan_amount, l.interest_rate,
    l.tenure_months, l.emi_amount, l.disbursal_date, l.days_past_due,
    l.outstanding_amount, l.loan_status, l.dpd_bucket, l.is_npa,
    c.region, c.city, c.employment_type, c.credit_band, c.age_group
FROM fact_loan l
JOIN dim_customer c ON c.customer_id = l.customer_id;

-- ---------------------------------------------------------------------
-- VIEW 2: Customer 360 (one row per customer, everything about them)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_customer_360 AS
SELECT
    c.customer_id, c.gender, c.age, c.age_group, c.city, c.region,
    c.employment_type, c.annual_income, c.credit_score, c.credit_band,
    r.active_loans, r.total_outstanding, r.total_emi, r.dti_ratio,
    r.max_dpd, r.flagged_txns, r.risk_score, r.risk_category
FROM dim_customer c
LEFT JOIN customer_risk r ON r.customer_id = c.customer_id;

-- ---------------------------------------------------------------------
-- VIEW 3: Transactions with customer + region (for fraud/risk pages)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_transactions AS
SELECT
    t.txn_id, t.txn_date, t.txn_datetime, t.txn_hour, t.txn_type, t.channel,
    t.merchant_category, t.amount, t.is_international, t.is_high_value,
    t.is_night, t.is_risky_merchant, t.risk_flag,
    a.account_id, a.account_type, a.branch, a.customer_id, c.region
FROM fact_transaction t
JOIN dim_account  a ON a.account_id  = t.account_id
JOIN dim_customer c ON c.customer_id = a.customer_id;


-- =====================================================================
-- ANALYSIS QUERIES - practise these, interviewers love them
-- =====================================================================

-- Q1. Gross NPA % by region  (NPA outstanding / total outstanding)
SELECT region,
       ROUND(SUM(outstanding_amount) / 1e7, 2)                                  AS outstanding_cr,
       ROUND(100 * SUM(CASE WHEN is_npa = 1 THEN outstanding_amount END)
                 / SUM(outstanding_amount), 2)                                  AS gross_npa_pct
FROM vw_loan_portfolio
WHERE loan_status <> 'Closed'
GROUP BY region
ORDER BY gross_npa_pct DESC;

-- Q2. Default rate by credit band  (does a low credit score really mean more defaults?)
SELECT credit_band,
       COUNT(*)                         AS loans,
       SUM(is_npa)                      AS npa_loans,
       ROUND(100 * AVG(is_npa), 2)      AS npa_rate_pct
FROM vw_loan_portfolio
GROUP BY credit_band
ORDER BY npa_rate_pct DESC;

-- Q3. DPD bucket distribution by loan type (pivot with CASE WHEN)
SELECT loan_type,
       SUM(dpd_bucket = 'Current')    AS current_cnt,
       SUM(dpd_bucket = '1-30')       AS dpd_1_30,
       SUM(dpd_bucket = '31-60')      AS dpd_31_60,
       SUM(dpd_bucket = '61-89')      AS dpd_61_89,
       SUM(dpd_bucket = '90+ (NPA)')  AS dpd_90_plus
FROM fact_loan
WHERE loan_status <> 'Closed'
GROUP BY loan_type;

-- Q4. Top 3 riskiest customers in each region  (WINDOW FUNCTION: RANK)
WITH ranked AS (
    SELECT customer_id, region, risk_score, dti_ratio, max_dpd,
           RANK() OVER (PARTITION BY region ORDER BY risk_score DESC, dti_ratio DESC) AS rnk
    FROM vw_customer_360
)
SELECT * FROM ranked WHERE rnk <= 3 ORDER BY region, rnk;

-- Q5. Monthly transaction value + month-over-month growth  (CTE + LAG)
WITH monthly AS (
    SELECT DATE_FORMAT(txn_date, '%Y-%m') AS month,
           SUM(amount)                    AS total_amount,
           COUNT(*)                       AS txn_count
    FROM fact_transaction
    GROUP BY DATE_FORMAT(txn_date, '%Y-%m')
)
SELECT month, ROUND(total_amount, 0) AS total_amount, txn_count,
       ROUND(100 * (total_amount - LAG(total_amount) OVER (ORDER BY month))
                 / LAG(total_amount) OVER (ORDER BY month), 2) AS mom_growth_pct
FROM monthly
ORDER BY month;

-- Q6. Running total of disbursements by year  (window SUM)
SELECT YEAR(disbursal_date)                                       AS yr,
       ROUND(SUM(loan_amount) / 1e7, 2)                           AS disbursed_cr,
       ROUND(SUM(SUM(loan_amount)) OVER (ORDER BY YEAR(disbursal_date)) / 1e7, 2) AS running_total_cr
FROM fact_loan
GROUP BY YEAR(disbursal_date)
ORDER BY yr;

-- Q7. Which channels/merchants generate the most risk-flagged transactions?
SELECT channel, merchant_category,
       COUNT(*)                        AS txns,
       SUM(risk_flag)                  AS flagged,
       ROUND(100 * AVG(risk_flag), 2)  AS flagged_pct
FROM fact_transaction
GROUP BY channel, merchant_category
HAVING SUM(risk_flag) > 0
ORDER BY flagged DESC
LIMIT 10;

-- Q8. Customers with high DTI AND overdue loans -> collections priority list
SELECT customer_id, annual_income, total_emi, dti_ratio, max_dpd, risk_category
FROM vw_customer_360
WHERE dti_ratio > 0.5 AND max_dpd >= 30
ORDER BY max_dpd DESC, dti_ratio DESC;

-- Q9. Did the index help?  EXPLAIN shows HOW MySQL runs a query.
--     Look at the "key" column: it should show idx_txn_account_date, and
--     "rows" should be small (not the whole table).
EXPLAIN
SELECT * FROM fact_transaction
WHERE account_id = 'A000123' AND txn_date >= '2026-01-01';
