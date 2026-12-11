"""Build the DuckDB database from the raw files and export every q_ view.

Run from the repo root:  python src/run_pipeline.py
"""
from pathlib import Path

import duckdb

ROOT = Path(__file__).resolve().parents[1]
DB = ROOT / "data" / "agrisense.duckdb"
OUT = ROOT / "data" / "processed"
SQL_FILES = ["01_load_and_clean.sql", "02_quality_checks.sql", "03_analysis.sql"]


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    con = duckdb.connect(str(DB))
    # SQL files use paths relative to the repo root
    con.execute(f"set file_search_path = '{ROOT.as_posix()}'")
    for name in SQL_FILES:
        con.execute((ROOT / "sql" / name).read_text())
        print(f"ran {name}")

    views = [r[0] for r in con.execute(
        "select table_name from information_schema.tables "
        "where table_type = 'VIEW' and table_name like 'q%' order by 1").fetchall()]
    for v in views:
        df = con.execute(f"select * from {v}").df()
        df.to_csv(OUT / f"{v}.csv", index=False)
        print(f"  {v}: {len(df)} rows")

    # tidy tables for the dashboard / anyone who wants to slice further
    con.execute(f"copy (select * from state_crop_year order by all) to '{(OUT / 'state_crop_year.csv').as_posix()}' (header)")
    con.execute(f"copy (select * from rain_state where yr >= 2002 order by all) to '{(OUT / 'rain_state_monsoon.csv').as_posix()}' (header)")
    con.close()


if __name__ == "__main__":
    main()
