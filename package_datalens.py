"""Build a shareable local kit with an offline guide and unmodified CSVs."""
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

import markdown

root = Path(__file__).resolve().parent
guide = (root / "docs/datalens.md").read_text(encoding="utf-8")
html = markdown.markdown(guide, extensions=["tables"])
page = """<!doctype html><html lang="ru"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Olist · Настройка DataLens</title>
<style>
body{max-width:970px;margin:auto;padding:20px;font:16px/1.55 Arial,sans-serif;color:#182b41}
a{color:#106570}h2{border-top:1px solid #cadee3;padding-top:18px}
code{font:90% monospace;color:#16455a;overflow-wrap:anywhere}
table{width:100%;border-collapse:collapse;font-size:94%}th,td{text-align:left;padding:8px;
border-bottom:1px solid #dfe5ec}th{background:#edf5f6}li{margin:8px 0}
</style><body>""" + html + "</body></html>"
files = ["exports/dashboard_orders.csv", "exports/dashboard_cohorts.csv", "docs/index.html",
         "docs/revenue.png", "docs/sla.png", "docs/datalens.md"]
target = root / "exports/olist-datalens.zip"
with ZipFile(target, "w", compression=ZIP_DEFLATED) as out:
    out.writestr("docs/datalens.html", page)
    for name in files:
        out.write(root / name, name)
with ZipFile(target) as bundle:
    if bundle.testzip() is not None or any(bundle.read(f) != (root / f).read_bytes() for f in files):
        raise ValueError("Invalid publication bundle")
    print(target.name, target.stat().st_size, "bytes", bundle.namelist())
