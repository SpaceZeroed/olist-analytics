"""Rebuild the Olist warehouse and publish local, reproducible extracts."""
import argparse
import hashlib
import os
import shutil
import urllib.request
from pathlib import Path
from zipfile import ZipFile

import psycopg
from psycopg import sql

ROOT = Path(__file__).resolve().parent
DATA = ROOT / "data" / "olist.zip"
OUTPUT = ROOT / "exports"
URL = "https://api.kaggle.com/v1/datasets/download/olistbr/brazilian-ecommerce"
SHA256 = "967e41e04fc306fe604e2a693f488995a8b41e5047418f8a5c8e4abd6deca784"
DSN = os.getenv("OLIST_DSN", "postgresql://olist:olist_local@127.0.0.1:55439/olist")
TABLES = {
    "customers": 99441, "sellers": 3095, "category_translation": 71,
    "products": 32951, "orders": 99441, "order_items": 112650,
    "order_payments": 103886, "order_reviews": 99224, "geolocation": 1000163,
}
EXPORTS = {
    "audit": "metric",
    "mart_orders_funnel": "month, step",
    "mart_cohorts_retention": "cohort, age_months",
    "mart_sla_impact": "dimension, late_rank, segment, bucket_order",
    "dashboard_orders": "month, buyer_no, order_no",
    "dashboard_cohorts": "month, state, category, age_months",
}


def get_archive():
    DATA.parent.mkdir(exist_ok=True)
    path = DATA if DATA.exists() else DATA.with_suffix(".part")
    if path != DATA:
        with urllib.request.urlopen(URL, timeout=180) as src, path.open("wb") as target:
            shutil.copyfileobj(src, target)
    with path.open("rb") as src:
        if hashlib.file_digest(src, "sha256").hexdigest() != SHA256:
            raise ValueError(f"{path}: архив отличается от проверенного снимка Olist")
    if path != DATA:
        path.replace(DATA)


def run_sql(cur, name):
    cur.execute((ROOT / name).read_text(encoding="utf-8"))


def load(cur):
    run_sql(cur, "sql/01_schema.sql")
    with ZipFile(DATA) as archive:
        for table, expected in TABLES.items():
            name = ("product_category_name_translation.csv" if table == "category_translation"
                    else f"olist_{table}_dataset.csv")
            columns = ""
            if table == "geolocation":
                columns = ("(geolocation_zip_code_prefix, geolocation_lat, geolocation_lng,"
                           "geolocation_city, geolocation_state)")
            with archive.open(name) as src:
                # The translation header starts with a UTF-8 byte order mark.
                with cur.copy(f"COPY {table}{columns} FROM STDIN (FORMAT CSV, HEADER MATCH)") as sink:
                    sink.write(src.readline().removeprefix(b"\xef\xbb\xbf"))
                    while chunk := src.read(256 * 1024):
                        sink.write(chunk)
            if cur.rowcount != expected:
                raise ValueError(f"{table}: {cur.rowcount} != {expected}")
            print(f"{table}: {cur.rowcount:,}", flush=True)
            cur.execute(sql.SQL("ANALYZE {}").format(sql.Identifier(table)))
    run_sql(cur, "sql/02_facts.sql")


def export(cur):
    OUTPUT.mkdir(exist_ok=True)
    for name, order in EXPORTS.items():
        path = OUTPUT / f"{name}.csv"
        query = f"COPY (SELECT * FROM {name} ORDER BY {order}) TO STDOUT WITH CSV HEADER"
        with cur.copy(query) as data, path.open("wb") as target:
            for chunk in data:
                target.write(chunk)
        print(path.relative_to(ROOT))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Only test the existing warehouse")
    args = parser.parse_args()
    if not args.check:
        get_archive()
    with psycopg.connect(DSN, connect_timeout=10) as conn, conn.cursor() as cur:
        if not args.check:
            load(cur)
            for name in ("03_marts", "04_audit", "05_dashboard"):
                run_sql(cur, f"sql/{name}.sql")
        cur.execute("SET LOCAL search_path = olist, pg_catalog")
        run_sql(cur, "tests/checks.sql")
        print("SQL checks passed")
        if not args.check:
            export(cur)
    if not args.check:
        from dashboard import build
        build()


if __name__ == "__main__":
    main()
