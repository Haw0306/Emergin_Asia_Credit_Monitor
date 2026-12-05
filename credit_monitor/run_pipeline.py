"""Run every SQL step in order with DuckDB and export the report tables to data/output/."""
from pathlib import Path
import duckdb

ROOT = Path(__file__).parent
OUT = ROOT / "data" / "output"
OUT.mkdir(parents=True, exist_ok=True)

con = duckdb.connect(str(ROOT / "credit_monitor.duckdb"))
for sql_file in sorted((ROOT / "sql").glob("*.sql")):
    print(f"running {sql_file.name}")
    con.execute(sql_file.read_text())

for table in ["dq_results", "weekly_health", "vintage_90plus", "roll_rates", "bank_recon"]:
    con.execute(f"COPY {table} TO '{OUT / (table + '.csv')}' (HEADER, DELIMITER ',')")
    n = con.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]
    print(f"  exported {table}: {n:,} rows")
