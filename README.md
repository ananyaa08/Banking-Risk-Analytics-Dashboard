# Banking Risk Analytics Dashboard — Python · MySQL · Power BI

End-to-end project: messy bank data → cleaned in Python → loaded into MySQL with
validated schema, indexes and a refresh procedure → Power BI dashboard with DAX,
drilldowns, risk flags and row-level security.

```
banking-risk-analytics/
├── data/raw/          4 messy CSVs (made by script 01)
├── data/clean/        5 clean CSVs (made by script 02)  -> go into MySQL
├── python/
│   ├── 01_generate_data.py     create sample bank data (with deliberate errors)
│   ├── 02_eda_cleaning.py      EDA, cleaning, imputation, outliers, risk score
│   ├── 03_load_to_mysql.py     (option) load CSVs to MySQL + run ETL from Python
│   └── 04_dashboard_preview.py picture of the target dashboard
├── sql/
│   ├── 01_create_schema.sql          staging + final tables, keys, checks, indexes
│   ├── 02_load_staging.sql           LOAD DATA from CSV into staging
│   ├── 03_validation_checks.sql      data-quality checks (should all be 0)
│   ├── 04_etl_refresh_procedure.sql  stored procedure: validate + upsert + log
│   └── 05_views_and_analysis.sql     views for Power BI + 9 interview queries
├── powerbi/
│   ├── dax_measures.dax              all DAX measures + RLS rules
│   └── POWER_BI_BUILD_GUIDE.md       click-by-click dashboard build
└── outputs/  eda_charts.png, dashboard_preview.png
```

## Run order

```bash
pip install pandas numpy matplotlib          # step 1-2
python python/01_generate_data.py
python python/02_eda_cleaning.py
python python/04_dashboard_preview.py        # optional
```

MySQL Workbench (MySQL 8.0.16 or newer):
1. Run `sql/01_create_schema.sql`
2. Edit the file paths in `sql/02_load_staging.sql`, run it
   (or: `pip install sqlalchemy pymysql` and run `python/03_load_to_mysql.py`)
3. Run `sql/03_validation_checks.sql` – every row should show 0
4. Run `sql/04_etl_refresh_procedure.sql`
5. Run `sql/05_views_and_analysis.sql`

Power BI Desktop: follow `powerbi/POWER_BI_BUILD_GUIDE.md`.
