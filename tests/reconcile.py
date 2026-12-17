"""Recompute the main published numbers from the raw archive with only the standard library."""
import csv
from collections import Counter
from decimal import Decimal
from datetime import date
from io import TextIOWrapper
from pathlib import Path
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]


def rows(name):
    with archive.open(f"olist_{name}_dataset.csv") as f:
        yield from csv.DictReader(TextIOWrapper(f, encoding="utf-8-sig", newline=""))


with ZipFile(ROOT / "data/olist.zip") as archive:
    buyers = {r["customer_id"]: r["customer_unique_id"] for r in rows("customers")}
    delivered = {r["order_id"]: r for r in rows("orders") if r["order_status"] == "delivered"}
    gmv = sum(Decimal(r["price"]) for r in rows("order_items") if r["order_id"] in delivered)
    purchases = Counter(buyers[r["customer_id"]] for r in delivered.values())
    last = {}
    for review in rows("order_reviews"):
        key = review["order_id"]
        # For tied timestamps the smaller review_id wins.
        rank = (review["review_answer_timestamp"], -int(review["review_id"], 16))
        if key not in last or rank > last[key][0]:
            last[key] = (rank, int(review["review_score"]))

assert (len(delivered), len(purchases), gmv) == (96478, 93358, Decimal("13221498.11"))
assert sum(n > 1 for n in purchases.values()) == 2801
counts = Counter()
for key, order in delivered.items():
    arrival = order["order_delivered_customer_date"]
    if not arrival:
        continue
    days = (date.fromisoformat(arrival[:10]) -
            date.fromisoformat(order["order_estimated_delivery_date"][:10])).days
    bucket = 1 + (days > 0) + (days > 3) + (days > 7)
    counts[bucket, "orders"] += 1
    if key in last:
        (answer, _), score = last[key]
        counts[bucket, "reviews"] += 1
        counts[bucket, "negative"] += score <= 2
        if answer >= arrival:
            counts[bucket, "after_reviews"] += 1
            counts[bucket, "after_negative"] += score <= 2

with (ROOT / "exports/mart_sla_impact.csv").open(encoding="utf-8") as f:
    totals = [r for r in csv.DictReader(f) if r["dimension"] == "overall" and r["bucket"] != "all"]
assert len(totals) == 4
for r in totals:
    for field in ("orders", "reviews", "negative", "after_reviews", "after_negative"):
        assert int(r[field]) == counts[int(r["bucket_order"]), field], (r["bucket"], field)
print("Raw CSV and SQL agree on delivered orders, customers, GMV and all four SLA groups")
