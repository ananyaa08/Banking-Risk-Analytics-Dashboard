"""
STEP 3 (Python way) - Load clean CSVs into MySQL staging, then run the ETL
==========================================================================
This is the alternative to sql/02_load_staging.sql. Use whichever is easier.

Before running:
  1. Run sql/01_create_schema.sql and sql/04_etl_refresh_procedure.sql
     once in MySQL Workbench (creates tables + the procedure).
  2. pip install sqlalchemy pymysql
  3. Change PASSWORD below.

Run:  python python/03_load_to_mysql.py
"""
from pathlib import Path
import pandas as pd
from sqlalchemy import create_engine, text

USER, PASSWORD, HOST, DB = "root", "your_password", "localhost", "bank_risk"
engine = create_engine(f"mysql+pymysql://{USER}:{PASSWORD}@{HOST}:3306/{DB}")

CLEAN = Path(__file__).resolve().parents[1] / "data" / "clean"
files = {
    "stg_customers":     "customers_clean.csv",
    "stg_accounts":      "accounts_clean.csv",
    "stg_loans":         "loans_clean.csv",
    "stg_transactions":  "transactions_clean.csv",
    "stg_customer_risk": "customer_risk.csv",
}

with engine.begin() as conn:
    for table, file in files.items():
        df = pd.read_csv(CLEAN / file)
        conn.execute(text(f"TRUNCATE TABLE {table}"))          # empty staging first
        # if_exists="append" keeps OUR table design (types) instead of pandas guessing
        df.to_sql(table, conn, if_exists="append", index=False, chunksize=5000)
        print(f"{table:20s} <- {len(df):>6,} rows")

    conn.execute(text("CALL sp_refresh_bank_data()"))          # staging -> final tables
    log = pd.read_sql("SELECT * FROM etl_log ORDER BY run_id DESC LIMIT 5", conn)
    print("\nETL log:\n", log.to_string(index=False))
