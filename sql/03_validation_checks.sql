-- =====================================================================
-- STEP 3c : DATA VALIDATION CHECKS (run on STAGING before loading)
-- =====================================================================
-- Think of this as a security check at the airport: every query below
-- should return 0 (or an empty result). If not, something is wrong
-- with the incoming file and we investigate BEFORE it reaches the
-- dashboard.
-- =====================================================================
USE bank_risk;

-- 1. COMPLETENESS : no missing keys
SELECT 'customers missing id'   AS check_name, COUNT(*) AS bad_rows FROM stg_customers    WHERE customer_id IS NULL OR customer_id = ''
UNION ALL
SELECT 'loans missing id',          COUNT(*) FROM stg_loans        WHERE loan_id IS NULL OR loan_id = ''
UNION ALL
SELECT 'transactions missing id',   COUNT(*) FROM stg_transactions WHERE txn_id IS NULL OR txn_id = ''

-- 2. UNIQUENESS : no duplicate primary keys
UNION ALL
SELECT 'duplicate customer ids', COUNT(*) FROM (
    SELECT customer_id FROM stg_customers GROUP BY customer_id HAVING COUNT(*) > 1) d
UNION ALL
SELECT 'duplicate txn ids', COUNT(*) FROM (
    SELECT txn_id FROM stg_transactions GROUP BY txn_id HAVING COUNT(*) > 1) d

-- 3. VALIDITY : values inside allowed ranges
UNION ALL
SELECT 'invalid age',          COUNT(*) FROM stg_customers    WHERE age NOT BETWEEN 18 AND 100
UNION ALL
SELECT 'invalid credit score', COUNT(*) FROM stg_customers    WHERE credit_score NOT BETWEEN 300 AND 900
UNION ALL
SELECT 'non-positive amount',  COUNT(*) FROM stg_transactions WHERE amount <= 0
UNION ALL
SELECT 'negative DPD',         COUNT(*) FROM stg_loans        WHERE days_past_due < 0

-- 4. REFERENTIAL INTEGRITY : every child row has a parent
--    (LEFT JOIN + IS NULL = "find rows with no match")
UNION ALL
SELECT 'loans with unknown customer', COUNT(*)
FROM stg_loans l LEFT JOIN stg_customers c ON l.customer_id = c.customer_id
WHERE c.customer_id IS NULL
UNION ALL
SELECT 'txns with unknown account', COUNT(*)
FROM stg_transactions t LEFT JOIN stg_accounts a ON t.account_id = a.account_id
WHERE a.account_id IS NULL

-- 5. CONSISTENCY : business rules agree with each other
UNION ALL
SELECT 'NPA flag mismatch', COUNT(*) FROM stg_loans
WHERE (days_past_due >= 90 AND is_npa = 0) OR (days_past_due < 90 AND is_npa = 1)
UNION ALL
SELECT 'closed loan with outstanding', COUNT(*) FROM stg_loans
WHERE loan_status = 'Closed' AND outstanding_amount > 0;

-- 6. RECONCILIATION : totals in staging vs final (run AFTER the load)
SELECT
    (SELECT ROUND(SUM(amount), 2) FROM stg_transactions) AS staging_total,
    (SELECT ROUND(SUM(amount), 2) FROM fact_transaction) AS final_total;
-- These two numbers should match exactly.
