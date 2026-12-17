"""Optional end-to-end checks for the self-contained HTML. Requires Playwright Chromium."""
import re
from pathlib import Path

from playwright.sync_api import sync_playwright

root = Path(__file__).resolve().parents[1]
errors = []


def numbers(selector):
    return [re.sub(r"\s", "", value) for value in page.locator(selector).all_text_contents()]


with sync_playwright() as pw:
    browser = pw.chromium.launch()
    page = browser.new_page(viewport={"width": 1360, "height": 940}, offline=True)
    page.on("pageerror", lambda exc: errors.append(str(exc)))
    page.goto((root / "docs/index.html").as_uri())
    page.wait_for_selector(".card", timeout=15000)
    assert numbers(".card strong") == ["13221498", "96478", "137,04", "3,23%"]
    assert page.locator("tbody tr").count() == 23
    page.screenshot(path=str(root / "docs/revenue.png"), full_page=True)
    page.select_option("#mode", "1")
    assert numbers("tbody tr:first-child td")[2] == "134,97"
    page.click("#delivery")
    page.wait_for_selector("#dimension")
    assert numbers(".card strong") == ["96470", "6,77%", "12,81%", "32,46%"], numbers(".card strong")
    assert numbers(".slabar b")[-1] == "79,29%"
    page.screenshot(path=str(root / "docs/sla.png"), full_page=True)
    page.select_option("#when", "1")
    assert numbers(".slabar b")[-1] == "30,26%"
    page.select_option("#dimension", "2")
    assert numbers("tbody tr:first-child td")[:2] == ["bedbathtable", "684"]
    page.select_option("#state", label="RJ")
    assert numbers(".card strong")[:2] == ["12350", "12,11%"]
    page.select_option("#category", label="health beauty")
    page.select_option("#start", label="03.2018")
    page.select_option("#end", label="03.2018")
    assert numbers(".card strong")[0] == "58", numbers(".card strong")
    page.select_option("#start", label="11.2016")
    page.select_option("#end", label="11.2016")
    assert page.locator(".empty").count() == 1
    page.click("#reset")
    page.set_viewport_size({"width": 390, "height": 844})
    for tab in ("#delivery", "#finance"):
        page.click(tab)
        page.wait_for_selector(tab + '[aria-pressed="true"]')
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
    assert not errors, errors
    browser.close()
    print("Both sheets, mobile width, filter combinations, empty selection and reset passed")
