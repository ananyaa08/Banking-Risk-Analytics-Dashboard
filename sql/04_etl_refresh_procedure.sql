-- =====================================================================
-- STEP 3d : ETL REFRESH PROCEDURE  (the "T" + "L" = Transform + Load)
-- =====================================================================
-- A STORED PROCEDURE is a saved SQL program. Instead of running 10
-- queries by hand every time new data arrives, we just run:
--
--        CALL sp_refresh_bank_data();
--
-- What it does for each table:
--   1. Copy BAD rows from staging into etl_rejects (with a reason)
--   2. UPSERT the GOOD rows into the final table
--        UPSERT = UPDATE if the id already exists, else INSERT
--        (MySQL: INSERT ... ON DUPLICATE KEY UPDATE)
--   3. Write a line in etl_log (how many rows, success/fail)
-- Everything runs inside one TRANSACTION: if any step fails, everything
-- is ROLLED BACK, so the dashboard never sees half-loaded data.
--
-- Transactions table uses INCREMENTAL load: only txn_ids that are not
-- already in the final table are inserted (old transactions never change).
-- =====================================================================
USE bank_risk;

DROP PROCEDURE IF EXISTS sp_refresh_bank_data;

DELIMITER $$

CREATE PROCEDURE sp_refresh_bank_data()
BEGIN
    DECLARE v_rows INT DEFAULT 0;

    -- If ANY error happens: undo everything and record the failure
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        INSERT INTO etl_log (table_name, status) VALUES ('ALL', 'FAILED');
    END;

    START TRANSACTION;

    -- ===================== 1. CUSTOMERS =====================
    INSERT INTO etl_rejects (table_name, record_id, reason)
    SELECT 'dim_customer', customer_id, 'invalid age / credit score / missing id'
    FROM stg_customers
    WHERE customer_id IS NULL OR age NOT BETWEEN 18 AND 100
       OR credit_score NOT BETWEEN 300 AND 900;

    INSERT INTO dim_customer (customer_id, gender, age, city, region, employment_type,
                              annual_income, credit_score, credit_band, age_group,
                              credit_score_imputed, join_date)
    SELECT * FROM (
        SELECT customer_id, gender, age, TRIM(city) AS city, region, employment_type,
               annual_income, credit_score, credit_band, age_group,
               credit_score_imputed, join_date
        FROM stg_customers
        WHERE customer_id IS NOT NULL
          AND age BETWEEN 18 AND 100
          AND credit_score BETWEEN 300 AND 900
    ) AS s
    ON DUPLICATE KEY UPDATE
        age = s.age, city = s.city, region = s.region, employment_type = s.employment_type,
        annual_income = s.annual_income, credit_score = s.credit_score,
        credit_band = s.credit_band, age_group = s.age_group,
        credit_score_imputed = s.credit_score_imputed;
    SET v_rows = ROW_COUNT();
    INSERT INTO etl_log (table_name, rows_in_stage, rows_loaded, status)
    SELECT 'dim_customer', COUNT(*), v_rows, 'SUCCESS' FROM stg_customers;

    -- ===================== 2. ACCOUNTS =====================
    INSERT INTO dim_account (account_id, customer_id, account_type, branch,
                             open_date, current_balance, status)
    SELECT * FROM (
        SELECT a.account_id, a.customer_id, a.account_type, a.branch,
               a.open_date, a.current_balance, a.status
        FROM stg_accounts a
        JOIN dim_customer c ON c.customer_id = a.customer_id    -- parent must exist
    ) AS s
    ON DUPLICATE KEY UPDATE
        current_balance = s.current_balance, status = s.status;
    SET v_rows = ROW_COUNT();
    INSERT INTO etl_log (table_name, rows_in_stage, rows_loaded, status)
    SELECT 'dim_account', COUNT(*), v_rows, 'SUCCESS' FROM stg_accounts;

    -- ===================== 3. LOANS =====================
    INSERT INTO etl_rejects (table_name, record_id, reason)
    SELECT 'fact_loan', l.loan_id, 'customer not found or bad amount'
    FROM stg_loans l LEFT JOIN dim_customer c ON c.customer_id = l.customer_id
    WHERE c.customer_id IS NULL OR l.loan_amount <= 0;

    INSERT INTO fact_loan (loan_id, customer_id, loan_type, loan_amount, interest_rate,
                           tenure_months, emi_amount, disbursal_date, days_past_due,
                           outstanding_amount, loan_status, dpd_bucket, is_npa)
    SELECT * FROM (
        SELECT l.loan_id, l.customer_id, l.loan_type, l.loan_amount, l.interest_rate,
               l.tenure_months, l.emi_amount, l.disbursal_date, l.days_past_due,
               l.outstanding_amount, l.loan_status, l.dpd_bucket,
               CASE WHEN l.days_past_due >= 90 THEN 1 ELSE 0 END AS is_npa  -- recompute in SQL
        FROM stg_loans l
        JOIN dim_customer c ON c.customer_id = l.customer_id
        WHERE l.loan_amount > 0
    ) AS s
    ON DUPLICATE KEY UPDATE                          -- DPD and balance change every month
        days_past_due = s.days_past_due, outstanding_amount = s.outstanding_amount,
        loan_status = s.loan_status, dpd_bucket = s.dpd_bucket, is_npa = s.is_npa;
    SET v_rows = ROW_COUNT();
    INSERT INTO etl_log (table_name, rows_in_stage, rows_loaded, status)
    SELECT 'fact_loan', COUNT(*), v_rows, 'SUCCESS' FROM stg_loans;

    -- ===================== 4. TRANSACTIONS (incremental) =====================
    INSERT INTO etl_rejects (table_name, record_id, reason)
    SELECT 'fact_transaction', txn_id, 'non-positive amount'
    FROM stg_transactions WHERE amount <= 0;

    INSERT INTO fact_transaction (txn_id, account_id, txn_datetime, txn_date, txn_type,
                                  channel, merchant_category, amount, is_international,
                                  is_high_value, txn_hour, is_night, is_risky_merchant, risk_flag)
    SELECT t.txn_id, t.account_id, t.txn_datetime, t.txn_date, t.txn_type,
           t.channel, t.merchant_category, t.amount, t.is_international,
           t.is_high_value, t.txn_hour, t.is_night, t.is_risky_merchant, t.risk_flag
    FROM stg_transactions t
    JOIN dim_account a           ON a.account_id = t.account_id
    LEFT JOIN fact_transaction f ON f.txn_id     = t.txn_id
    WHERE f.txn_id IS NULL                 -- only NEW transactions (incremental load)
      AND t.amount > 0;
    SET v_rows = ROW_COUNT();
    INSERT INTO etl_log (table_name, rows_in_stage, rows_loaded, status)
    SELECT 'fact_transaction', COUNT(*), v_rows, 'SUCCESS' FROM stg_transactions;

    -- ===================== 5. CUSTOMER RISK =====================
    INSERT INTO customer_risk (customer_id, active_loans, total_outstanding, total_emi,
                               dti_ratio, max_dpd, flagged_txns, risk_score, risk_category)
    SELECT * FROM (
        SELECT r.customer_id, r.active_loans, r.total_outstanding, r.total_emi,
               r.dti_ratio, r.max_dpd, r.flagged_txns, r.risk_score, r.risk_category
        FROM stg_customer_risk r
        JOIN dim_customer c ON c.customer_id = r.customer_id
    ) AS s
    ON DUPLICATE KEY UPDATE
        active_loans = s.active_loans, total_outstanding = s.total_outstanding,
        total_emi = s.total_emi, dti_ratio = s.dti_ratio, max_dpd = s.max_dpd,
        flagged_txns = s.flagged_txns, risk_score = s.risk_score,
        risk_category = s.risk_category;
    SET v_rows = ROW_COUNT();
    INSERT INTO etl_log (table_name, rows_in_stage, rows_loaded, status)
    SELECT 'customer_risk', COUNT(*), v_rows, 'SUCCESS' FROM stg_customer_risk;

    COMMIT;
END$$

DELIMITER ;

-- ---------------------------------------------------------------------
-- RUN IT
-- ---------------------------------------------------------------------
CALL sp_refresh_bank_data();

-- See the diary of the run
SELECT * FROM etl_log ORDER BY run_id DESC LIMIT 10;

-- Row counts in final tables
SELECT 'dim_customer' AS tbl, COUNT(*) AS n FROM dim_customer
UNION ALL SELECT 'dim_account',      COUNT(*) FROM dim_account
UNION ALL SELECT 'fact_loan',        COUNT(*) FROM fact_loan
UNION ALL SELECT 'fact_transaction', COUNT(*) FROM fact_transaction
UNION ALL SELECT 'customer_risk',    COUNT(*) FROM customer_risk;

-- ---------------------------------------------------------------------
-- OPTIONAL: refresh automatically every day at 2 AM (MySQL Event Scheduler)
-- ---------------------------------------------------------------------
-- SET GLOBAL event_scheduler = ON;
-- CREATE EVENT ev_daily_refresh
--     ON SCHEDULE EVERY 1 DAY STARTS (CURRENT_DATE + INTERVAL 1 DAY + INTERVAL 2 HOUR)
--     DO CALL sp_refresh_bank_data();
