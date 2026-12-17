"""Pack only the fields needed by the two interactive sheets into a single HTML file."""
import base64
import csv
import gzip
import json
from decimal import Decimal
from pathlib import Path

ROOT = Path(__file__).resolve().parent
FIELDS = ("state", "category", "route", "seller_code")


def month_number(date):
    return int(date[:4]) * 12 + int(date[5:7]) - 1


def build():
    labels = {field: {} for field in FIELDS}
    orders = []
    with (ROOT / "exports/dashboard_orders.csv").open(encoding="utf-8", newline="") as src:
        for row in csv.DictReader(src):
            keys = [index.setdefault(row[key], len(index)) for key, index in labels.items()]
            orders.append([
                month_number(row["month"]), *keys, int(row["buyer_no"]), int(row["order_no"]),
                int(Decimal(row["gmv_brl"]) * 100), int(row["delay_days"]) if row["eligible"] == "1" else None,
                int(row["reviews"]) + int(row["negative"]), int(row["after_arrival"]),
            ])
    payload = json.dumps([[list(d) for d in labels.values()], orders], separators=(",", ":"))
    encoded = base64.b64encode(gzip.compress(payload.encode(), mtime=0)).decode()
    template = (ROOT / "dashboard.html.in").read_text(encoding="utf-8")
    html = template.replace("__DATA__", encoded)
    for name in ("docs/index.html", "exports/olist.html"):
        (ROOT / name).write_text(html, encoding="utf-8")
        print(name)


if __name__ == "__main__":
    build()
