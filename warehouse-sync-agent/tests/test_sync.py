"""End-to-end tests against a mock PostgREST `products` table (same shape as schema.sql)."""
import csv
import json
import re
import sqlite3
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

import openpyxl
import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import sync_agent as sa  # noqa: E402

PRODUCTS = {}  # sku -> row
CATEGORIES = []
CALLS = []


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def do_PATCH(self):
        q = parse_qs(urlparse(self.path).query)
        skus = re.findall(r'"((?:[^"]|"")*)"', q["sku"][0][3:])
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert self.headers["apikey"] == "KEY"
        CALLS.append((skus, body))
        hit = []
        for s in skus:
            if s in PRODUCTS:
                PRODUCTS[s].update(body)
                hit.append({"sku": s})
        out = json.dumps(hit).encode()
        self.send_response(200); self.send_header("Content-Length", str(len(out))); self.end_headers()
        self.wfile.write(out)

    def _send(self, obj, code=200):
        out = json.dumps(obj).encode()
        self.send_response(code); self.send_header("Content-Length", str(len(out))); self.end_headers()
        self.wfile.write(out)

    def do_GET(self):
        if "/categories" in self.path:
            q = parse_qs(urlparse(self.path).query)["or"][0]
            active = parse_qs(urlparse(self.path).query).get("is_active") == ["eq.true"]
            return self._send([c for c in CATEGORIES if f'"{c["name"]}"' in q and (c["is_active"] or not active)][:1])
        self._send([])

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if "/categories" in self.path:
            cat = {"id": f"cat{len(CATEGORIES)}", "is_active": True, **body}
            CATEGORIES.append(cat)
            return self._send([cat], 201)
        done = []
        for row in body:
            assert row["category_id"] and row["name"] and row["price"] >= 0 and row["stock_quantity"] >= 0
            if row["sku"] not in PRODUCTS:  # on_conflict=sku, ignore-duplicates
                PRODUCTS[row["sku"]] = row
                done.append({"sku": row["sku"]})
        self._send(done, 201)


@pytest.fixture()
def server():
    PRODUCTS.clear(); CALLS.clear(); CATEGORIES.clear()
    for sku in ("111", "222", "333", "444"):
        PRODUCTS[sku] = {"sku": sku, "price": 1.0, "stock_quantity": 0, "is_active": False, "category_id": "c"}
    srv = HTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    yield f"http://127.0.0.1:{srv.server_port}"
    srv.shutdown()


def make_cfg(url, tmp, **kw):
    cfg = {"supabase_url": url, "supabase_service_key": "KEY", "mode": "folder",
           "folder": {"path": str(tmp / "exports")}, "state_file": "s.sqlite", "log_file": "l.log", **kw}
    p = tmp / "config.json"; p.write_text(json.dumps(cfg))
    return sa.load_config(p)


def write_xlsx(path, rows):
    wb = openpyxl.Workbook(); ws = wb.active
    ws.append(["تقرير المخزون"]); ws.append([])  # junk lines above the header
    ws.append(["رقم المادة", "الوصف", "سعر البيع", "الكمية"])
    for r in rows: ws.append(r)
    wb.save(path)


def test_folder_xlsx_delta_and_autohide(server, tmp_path):
    (tmp_path / "exports").mkdir()
    f = tmp_path / "exports" / "inv.xlsx"
    write_xlsx(f, [[111, "A", 2.5, 10], [222, "B", 1.25, 0], ["333", "C", "3.5", 3],
                   ["999", "not in app", 1, 1], [None, "junk", 0, 0]])
    eng = sa.SyncEngine(make_cfg(server, tmp_path), tmp_path)
    r = eng.sync_now()
    assert r.ok and r.read == 4 and r.skipped == 1 and r.unmatched == 0 and r.inserted == 1
    assert PRODUCTS["111"]["is_active"] is True and PRODUCTS["111"]["stock_quantity"] == 10
    assert PRODUCTS["111"]["stock_status"] == "in_stock"
    assert PRODUCTS["222"]["is_active"] is False and PRODUCTS["222"]["stock_status"] == "out_of_stock"
    assert PRODUCTS["333"]["price"] == 3.5 and PRODUCTS["333"]["stock_status"] == "low_stock"
    assert eng.in_stock_count() == 3
    # the unknown barcode was inserted under the (auto-created) fallback category, visible in the app
    assert PRODUCTS["999"]["category_id"] == CATEGORIES[0]["id"] and CATEGORIES[0]["name"] == "عام / غير مصنف"
    assert PRODUCTS["999"]["is_active"] is True and PRODUCTS["999"]["name_ar"] == "not in app"

    # unchanged file -> nothing pushed
    CALLS.clear()
    r = eng.sync_now()
    assert r.changed == 0 and CALLS == []

    # one price change + one stock drop to zero -> only those 2 pushed
    write_xlsx(f, [[111, "A", 2.75, 10], [222, "B", 1.25, 0], [333, "C", 3.5, 0], [999, "x", 1, 1]])
    r = eng.sync_now()
    assert r.changed == 2
    assert PRODUCTS["111"]["price"] == 2.75
    assert PRODUCTS["333"]["is_active"] is False


def test_auto_insert_off_leaves_unknown_barcodes_unmatched_and_reuses_category(server, tmp_path):
    (tmp_path / "exports").mkdir()
    write_xlsx(tmp_path / "exports" / "inv.xlsx", [[999, "x", 1, 0], [998, "y", 2, 2]])
    eng = sa.SyncEngine(make_cfg(server, tmp_path, auto_insert_new=False), tmp_path)
    r = eng.sync_now()
    assert r.inserted == 0 and r.unmatched == 2 and "999" not in PRODUCTS and CATEGORIES == []
    eng.cfg["auto_insert_new"] = True; eng.cfg["retry_unmatched_minutes"] = -1  # turned on later: previously unmatched rows are retried
    CATEGORIES.append({"id": "hidden", "name": "عام / غير مصنف", "is_active": False})  # inactive: never used
    CATEGORIES.append({"id": "existing", "name": "عام / غير مصنف", "is_active": True})
    r = eng.sync_now()
    assert r.inserted == 2 and PRODUCTS["999"]["is_active"] is False  # qty 0 -> inserted hidden
    assert PRODUCTS["998"]["category_id"] == "existing" and len(CATEGORIES) == 2


def test_csv_cp1256_semicolon(server, tmp_path):
    (tmp_path / "exports").mkdir()
    p = tmp_path / "exports" / "inv.csv"
    with open(p, "w", newline="", encoding="cp1256") as fh:
        w = csv.writer(fh, delimiter=";")
        w.writerow(["الباركود", "اسم المادة", "السعر", "الرصيد"]); w.writerow(["444", "د", "9", "7"])
    eng = sa.SyncEngine(make_cfg(server, tmp_path), tmp_path)
    assert eng.sync_now().ok
    assert PRODUCTS["444"]["stock_quantity"] == 7


def test_database_mode_sqlite_and_missing_deactivation(server, tmp_path):
    dbf = tmp_path / "pos.db"
    con = sqlite3.connect(dbf)
    con.execute("create table Items (barcode text, name text, price real, stock_quantity real)")
    con.executemany("insert into Items values (?,?,?,?)",
                    [("111", "A", 2, 5), ("222", "B", 3, 5), ("333", "C", 4, 5), ("444", "D", 5, 5)])
    con.commit(); con.close()
    cfg = make_cfg(server, tmp_path, mode="database", deactivate_missing=True,
                   database={"url": f"sqlite:///{dbf}", "query": "SELECT barcode, name, price, stock_quantity FROM Items",
                             "poll_seconds": 60})
    eng = sa.SyncEngine(cfg, tmp_path)
    assert eng.sync_now().ok and eng.in_stock_count() == 4

    con = sqlite3.connect(dbf); con.execute("delete from Items where barcode='444'"); con.commit(); con.close()
    r = eng.sync_now()
    assert r.deactivated == 1 and PRODUCTS["444"]["is_active"] is False and PRODUCTS["444"]["stock_quantity"] == 0

    # a truncated export must NOT wipe the catalogue
    con = sqlite3.connect(dbf); con.execute("delete from Items where barcode!='111'"); con.commit(); con.close()
    r = eng.sync_now()
    assert not r.ok and "غير كامل" in r.message
    assert PRODUCTS["222"]["is_active"] is True


def test_non_select_query_rejected(tmp_path):
    with pytest.raises(ValueError):
        sa.read_database({"url": "sqlite://", "query": "DELETE FROM Items"})


def test_runner_picks_up_new_file(server, tmp_path):
    (tmp_path / "exports").mkdir()
    cfg = make_cfg(server, tmp_path)
    cfg["folder"]["fallback_poll_seconds"] = 600
    eng = sa.SyncEngine(cfg, tmp_path)
    runner = sa.Runner(eng)
    runner.start()
    try:
        time.sleep(1)  # first sync fails: empty folder
        assert eng.last and not eng.last.ok
        write_xlsx(tmp_path / "exports" / "new.xlsx", [[111, "A", 2, 4]])
        for _ in range(40):
            time.sleep(0.5)
            if PRODUCTS["111"]["stock_quantity"] == 4:
                break
        assert PRODUCTS["111"]["stock_quantity"] == 4 and PRODUCTS["111"]["is_active"]
    finally:
        runner.stop()
