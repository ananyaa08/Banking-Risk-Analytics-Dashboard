-- =====================================================================
-- STEP 3a : CREATE DATABASE, STAGING TABLES AND FINAL TABLES (MySQL 8)
-- =====================================================================
-- Two layers:
--   1) STAGING tables (stg_*)  -> raw landing zone. Loose rules, no keys.
--                                 Data is dumped here first, as-is.
--   2) FINAL tables (dim_/fact_) -> strict rules: primary keys, foreign
--                                 keys, NOT NULL, CHECK constraints,
--                                 indexes. Only VALIDATED data goes here.
--
-- Why two layers?  If a bad file arrives, it breaks staging, not the
-- tables your Power BI dashboard reads from.
--
-- "dim" = dimension = descriptive info (who/what/where): customer, account
-- "fact" = events/numbers you measure: loans, transactions
-- This design is called a STAR SCHEMA.
-- =====================================================================

CREATE DATABASE IF NOT EXISTS bank_risk;
USE bank_risk;

-- ---------------------------------------------------------------------
-- 1. STAGING TABLES (raw landing zone)
-- ---------------------------------------------------------------------
DROP TABLE IF EXISTS stg_customers, stg_accounts, stg_loans, stg_transactions, stg_customer_risk;

CREATE TABLE stg_customers (
    customer_id VARCHAR(20), gender VARCHAR(10), age INT, city VARCHAR(50),
    region VARCHAR(20), employment_type VARCHAR(30), annual_income DECIMAL(14,2),
    credit_score INT, join_date DATE, credit_score_imputed TINYINT,
    credit_band VARCHAR(20), age_group VARCHAR(10)
);

CREATE TABLE stg_accounts (
    account_id VARCHAR(20), customer_id VARCHAR(20), account_type VARCHAR(20),
    branch VARCHAR(10), open_date DATE, current_balance DECIMAL(14,2), status VARCHAR(20)
);

CREATE TABLE stg_loans (
    loan_id VARCHAR(20), customer_id VARCHAR(20), loan_type VARCHAR(30),
    loan_amount DECIMAL(14,2), interest_rate DECIMAL(5,2), tenure_months INT,
    emi_amount DECIMAL(14,2), disbursal_date DATE, days_past_due INT,
    outstanding_amount DECIMAL(14,2), loan_status VARCHAR(20),
    dpd_bucket VARCHAR(20), is_npa TINYINT
);

CREATE TABLE stg_transactions (
    txn_id VARCHAR(20), account_id VARCHAR(20), txn_type VARCHAR(10),
    channel VARCHAR(20), merchant_category VARCHAR(30), amount DECIMAL(14,2),
    is_international TINYINT, is_high_value TINYINT, txn_hour INT, is_night TINYINT,
    is_risky_merchant TINYINT, risk_flag TINYINT, txn_date DATE, txn_datetime DATETIME
);

CREATE TABLE stg_customer_risk (
    customer_id VARCHAR(20), active_loans INT, total_outstanding DECIMAL(16,2),
    total_emi DECIMAL(14,2), dti_ratio DECIMAL(8,3), max_dpd INT,
    flagged_txns INT, risk_score INT, risk_category VARCHAR(10)
);

-- ---------------------------------------------------------------------
-- 2. FINAL TABLES (validated schema = strict rules)
-- ---------------------------------------------------------------------
-- Drop in child -> parent order because of foreign keys
DROP TABLE IF EXISTS customer_risk, fact_transaction, fact_loan, dim_account, dim_customer;

CREATE TABLE dim_customer (
    customer_id          VARCHAR(20)   PRIMARY KEY,           -- unique, not null
    gender               VARCHAR(10)   NOT NULL,
    age                  INT           NOT NULL CHECK (age BETWEEN 18 AND 100),
    city                 VARCHAR(50)   NOT NULL,
    region               VARCHAR(20)   NOT NULL,
    employment_type      VARCHAR(30)   NOT NULL,
    annual_income        DECIMAL(14,2) NOT NULL CHECK (annual_income >= 0),
    credit_score         INT           NOT NULL CHECK (credit_score BETWEEN 300 AND 900),
    credit_band          VARCHAR(20),
    age_group            VARCHAR(10),
    credit_score_imputed TINYINT       DEFAULT 0,
    join_date            DATE,
    updated_at           TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
);

CREATE TABLE dim_account (
    account_id      VARCHAR(20) PRIMARY KEY,
    customer_id     VARCHAR(20) NOT NULL,
    account_type    VARCHAR(20) NOT NULL,
    branch          VARCHAR(10),
    open_date       DATE,
    current_balance DECIMAL(14,2),
    status          VARCHAR(20),
    updated_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT fk_acc_customer FOREIGN KEY (customer_id) REFERENCES dim_customer(customer_id)
);

CREATE TABLE fact_loan (
    loan_id            VARCHAR(20)   PRIMARY KEY,
    customer_id        VARCHAR(20)   NOT NULL,
    loan_type          VARCHAR(30)   NOT NULL,
    loan_amount        DECIMAL(14,2) NOT NULL CHECK (loan_amount > 0),
    interest_rate      DECIMAL(5,2)  NOT NULL,
    tenure_months      INT           NOT NULL,
    emi_amount         DECIMAL(14,2) NOT NULL,
    disbursal_date     DATE          NOT NULL,
    days_past_due      INT           NOT NULL DEFAULT 0 CHECK (days_past_due >= 0),
    outstanding_amount DECIMAL(14,2) NOT NULL DEFAULT 0,
    loan_status        VARCHAR(20)   NOT NULL,
    dpd_bucket         VARCHAR(20),
    is_npa             TINYINT       NOT NULL DEFAULT 0,
    updated_at         TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT fk_loan_customer FOREIGN KEY (customer_id) REFERENCES dim_customer(customer_id)
);

CREATE TABLE fact_transaction (
    txn_id            VARCHAR(20)   PRIMARY KEY,
    account_id        VARCHAR(20)   NOT NULL,
    txn_datetime      DATETIME      NOT NULL,
    txn_date          DATE          NOT NULL,
    txn_type          VARCHAR(10)   NOT NULL,
    channel           VARCHAR(20),
    merchant_category VARCHAR(30),
    amount            DECIMAL(14,2) NOT NULL CHECK (amount > 0),
    is_international  TINYINT DEFAULT 0,
    is_high_value     TINYINT DEFAULT 0,
    txn_hour          INT,
    is_night          TINYINT DEFAULT 0,
    is_risky_merchant TINYINT DEFAULT 0,
    risk_flag         TINYINT DEFAULT 0,
    CONSTRAINT fk_txn_account FOREIGN KEY (account_id) REFERENCES dim_account(account_id)
);

CREATE TABLE customer_risk (
    customer_id       VARCHAR(20) PRIMARY KEY,
    active_loans      INT,
    total_outstanding DECIMAL(16,2),
    total_emi         DECIMAL(14,2),
    dti_ratio         DECIMAL(8,3),
    max_dpd           INT,
    flagged_txns      INT,
    risk_score        INT,
    risk_category     VARCHAR(10),
    updated_at        TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    CONSTRAINT fk_risk_customer FOREIGN KEY (customer_id) REFERENCES dim_customer(customer_id)
);

-- ---------------------------------------------------------------------
-- 3. INDEXES  (= the index at the back of a book)
-- ---------------------------------------------------------------------
-- Without an index MySQL reads EVERY row to find matches ("full table scan").
-- With an index it jumps straight to the rows. We index the columns we
-- JOIN on, FILTER on (WHERE) and GROUP BY most often.
-- (Primary keys are indexed automatically.)

CREATE INDEX idx_cust_region        ON dim_customer (region);
CREATE INDEX idx_cust_credit_band   ON dim_customer (credit_band);

CREATE INDEX idx_acc_customer       ON dim_account (customer_id);

CREATE INDEX idx_loan_customer      ON fact_loan (customer_id);
CREATE INDEX idx_loan_status_type   ON fact_loan (loan_status, loan_type);   -- composite index
CREATE INDEX idx_loan_dpd           ON fact_loan (days_past_due);

CREATE INDEX idx_txn_account_date   ON fact_transaction (account_id, txn_date);  -- composite
CREATE INDEX idx_txn_date           ON fact_transaction (txn_date);
CREATE INDEX idx_txn_risk           ON fact_transaction (risk_flag);

CREATE INDEX idx_risk_category      ON customer_risk (risk_category);

-- ---------------------------------------------------------------------
-- 4. ETL LOG TABLE  (keeps a diary of every data refresh)
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS etl_log (
    run_id        INT AUTO_INCREMENT PRIMARY KEY,
    run_time      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    table_name    VARCHAR(50),
    rows_in_stage INT,
    rows_rejected INT,
    rows_loaded   INT,
    status        VARCHAR(20)
);

-- Rejected rows go here so nothing is silently lost
CREATE TABLE IF NOT EXISTS etl_rejects (
    reject_id   INT AUTO_INCREMENT PRIMARY KEY,
    run_time    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    table_name  VARCHAR(50),
    record_id   VARCHAR(20),
    reason      VARCHAR(200)
);
