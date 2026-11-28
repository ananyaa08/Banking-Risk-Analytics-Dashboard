-- =====================================================================
-- STEP 3b : LOAD CLEAN CSVs INTO STAGING  (the "E" = Extract part)
-- =====================================================================
-- Option 1 (this file): MySQL's LOAD DATA command - fastest way.
-- Option 2: python/03_load_to_mysql.py does the same thing from Python.
--
-- BEFORE RUNNING:
--   1. Change C:/path/to/ below to YOUR folder (use forward slashes / ).
--   2. Allow file loading once (in MySQL Workbench as root):
--          SET GLOBAL local_infile = 1;
--      and in Workbench: Edit connection -> Advanced -> Others box ->
--          OPT_LOCAL_INFILE=1
-- =====================================================================
USE bank_risk;

TRUNCATE TABLE stg_customers;
TRUNCATE TABLE stg_accounts;
TRUNCATE TABLE stg_loans;
TRUNCATE TABLE stg_transactions;
TRUNCATE TABLE stg_customer_risk;

LOAD DATA LOCAL INFILE 'C:/path/to/banking-risk-analytics/data/clean/customers_clean.csv'
INTO TABLE stg_customers
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS;                         -- skip header row

LOAD DATA LOCAL INFILE 'C:/path/to/banking-risk-analytics/data/clean/accounts_clean.csv'
INTO TABLE stg_accounts
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS;

LOAD DATA LOCAL INFILE 'C:/path/to/banking-risk-analytics/data/clean/loans_clean.csv'
INTO TABLE stg_loans
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS;

LOAD DATA LOCAL INFILE 'C:/path/to/banking-risk-analytics/data/clean/transactions_clean.csv'
INTO TABLE stg_transactions
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS;

LOAD DATA LOCAL INFILE 'C:/path/to/banking-risk-analytics/data/clean/customer_risk.csv'
INTO TABLE stg_customer_risk
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS;

-- Quick check: did everything arrive?
SELECT 'stg_customers' AS tbl, COUNT(*) AS rows_loaded FROM stg_customers
UNION ALL SELECT 'stg_accounts',      COUNT(*) FROM stg_accounts
UNION ALL SELECT 'stg_loans',         COUNT(*) FROM stg_loans
UNION ALL SELECT 'stg_transactions',  COUNT(*) FROM stg_transactions
UNION ALL SELECT 'stg_customer_risk', COUNT(*) FROM stg_customer_risk;
-- Expected: 5000 / 6200 / 4000 / 59970 / 5000
