"""Altaibat warehouse sync agent: POS stock/price -> Supabase `products`.

Two sources (config "mode"):
  database  read-only SQL query against the POS database (SQLAlchemy/ODBC)
  folder    watch a folder for new/updated .xlsx / .csv inventory exports

Only changed rows are pushed (state cached in a tiny local SQLite file).
Products are matched by `sku` (= POS barcode). Barcodes not yet in Supabase are
inserted automatically (config `auto_insert_new`) into the active fallback category
"عام / غير مصنف" (created if missing; the hidden "غير مصنف" from the POS import is not used) so they show up
in the app; recategorise them later in the admin dashboard. `is_active` follows
`stock_quantity > 0`.

Run:  python sync_agent.py            GUI + tray
      python sync_agent.py --once     one sync, print result, exit (for Task Scheduler)
      python sync_agent.py --headless keep syncing without a window
"""

from __future__ import annotations

import argparse
import csv
import json
import logging
import logging.handlers
import os
import sqlite3
import sys
import threading
import time
from collections import defaultdict, deque
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path
from typing import Callable, Iterable

import requests

APP_NAME = "AltaibatSync"
FIELDS = ("barcode", "name", "price", "stock_quantity")
DEFAULT_COLUMNS = {
    "barcode": ["barcode", "sku", "رقم المادة", "الباركود"],
    "name": ["name", "description", "الوصف", "اسم المادة"],
    "price": ["price", "سعر البيع", "السعر"],
    "stock_quantity": ["stock_quantity", "quantity", "qty", "الكمية", "الرصيد"],
}
CHUNK = 100  # skus per PATCH request


def app_dir() -> Path:
    if getattr(sys, "frozen", False):
        return Path(sys.executable).resolve().parent
    return Path(__file__).resolve().parent


log = logging.getLogger(APP_NAME)


class MemoryLogHandler(logging.Handler):
    """Keeps the last lines for the GUI error/log pane."""

    def __init__(self, capacity: int = 300):
        super().__init__()
        self.lines: deque[str] = deque(maxlen=capacity)
        self.setFormatter(logging.Formatter("%(asctime)s  %(levelname)s  %(message)s", "%H:%M:%S"))

    def emit(self, record: logging.LogRecord) -> None:
        self.lines.append(self.format(record))


memory_log = MemoryLogHandler()


def setup_logging(log_file: Path | None) -> None:
    log.setLevel(logging.INFO)
    if memory_log not in log.handlers:
        log.addHandler(memory_log)
    if log_file and not any(isinstance(h, logging.handlers.RotatingFileHandler) for h in log.handlers):
        fh = logging.handlers.RotatingFileHandler(log_file, maxBytes=512_000, backupCount=2, encoding="utf-8")
        fh.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
        log.addHandler(fh)


# --------------------------------------------------------------------------- config

def load_config(path: Path) -> dict:
    with open(path, encoding="utf-8-sig") as f:
        cfg = json.load(f)
    for key in ("supabase_url", "supabase_service_key", "mode"):
        if not cfg.get(key):
            raise ValueError(f"config: '{key}' is required")
    if cfg["mode"] not in ("database", "folder"):
        raise ValueError("config: mode must be 'database' or 'folder'")
    cfg["supabase_url"] = cfg["supabase_url"].rstrip("/")
    cfg.setdefault("deactivate_missing", False)
    cfg.setdefault("missing_safety_ratio", 0.5)
    cfg.setdefault("low_stock_threshold", 5)
    cfg.setdefault("retry_unmatched_minutes", 60)
    cfg.setdefault("auto_insert_new", True)
    cfg.setdefault("fallback_category_name", "عام / غير مصنف")
    cfg.setdefault("state_file", "sync_state.sqlite")
    cfg.setdefault("log_file", "sync_agent.log")
    cfg.setdefault("folder", {}).setdefault("columns", DEFAULT_COLUMNS)
    cfg["folder"].setdefault("fallback_poll_seconds", 600)
    cfg.setdefault("database", {}).setdefault("poll_seconds", 300)
    return cfg


# --------------------------------------------------------------------------- row normalising

@dataclass
class Row:
    barcode: str
    name: str
    price: float
    qty: int


def clean_barcode(raw) -> str | None:
    if raw is None:
        return None
    if isinstance(raw, float) and raw.is_integer():
        raw = int(raw)
    s = str(raw).replace("‌", "").replace("‏", "").strip()
    if s.endswith(".0") and s[:-2].isdigit():  # "12345.0" from CSV/Excel
        s = s[:-2]
    return s or None


def to_number(raw) -> float | None:
    if raw is None or raw == "":
        return None
    if isinstance(raw, (int, float)):
        return float(raw)
    s = str(raw).strip().replace(",", "").replace("٫", ".")
    s = s.translate(str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789"))
    try:
        return float(s)
    except ValueError:
        return None


def normalize_rows(raw_rows: Iterable[tuple]) -> tuple[list[Row], int]:
    """raw_rows: (barcode, name, price, stock). Returns (rows, skipped)."""
    out: dict[str, Row] = {}
    skipped = 0
    for barcode, name, price, stock in raw_rows:
        code = clean_barcode(barcode)
        p = to_number(price)
        q = to_number(stock)
        # placeholder / junk rows: no barcode, no usable price (matches import_products.py)
        if not code or p is None or p <= 0 or q is None:
            skipped += 1
            continue
        out[code] = Row(code, (str(name).strip() if name else ""), round(p, 3), max(0, int(q)))
    return list(out.values()), skipped


# --------------------------------------------------------------------------- sources

def _map_columns(header: list, aliases: dict[str, list[str]]) -> dict[str, int] | None:
    names = [str(h).strip().lower() if h is not None else "" for h in header]
    mapping = {}
    for field_name in FIELDS:
        wanted = [a.lower() for a in aliases.get(field_name, [])]
        idx = next((i for i, n in enumerate(names) if n in wanted), None)
        if idx is None:
            return None
        mapping[field_name] = idx
    return mapping


def _rows_from_table(table: list[list], aliases: dict) -> list[tuple]:
    for i, header in enumerate(table[:15]):
        m = _map_columns(header, aliases)
        if m:
            return [tuple(r[m[f]] if m[f] < len(r) else None for f in FIELDS) for r in table[i + 1:]]
    raise ValueError("لم يتم العثور على صف العناوين (باركود/اسم/سعر/كمية) في الملف")


def read_export_file(path: Path, aliases: dict) -> list[tuple]:
    ext = path.suffix.lower()
    if ext == ".xlsx":
        import openpyxl

        wb = openpyxl.load_workbook(path, read_only=True, data_only=True)
        try:
            return _rows_from_table([list(r) for r in wb.active.iter_rows(values_only=True)], aliases)
        finally:
            wb.close()
    if ext == ".csv":
        for enc in ("utf-8-sig", "cp1256", "cp1252"):
            try:
                with open(path, newline="", encoding=enc) as f:
                    sample = f.read(4096)
                    f.seek(0)
                    try:
                        dialect = csv.Sniffer().sniff(sample, delimiters=",;\t")
                    except csv.Error:
                        dialect = csv.excel
                    return _rows_from_table(list(csv.reader(f, dialect)), aliases)
            except UnicodeDecodeError:
                continue
        raise ValueError("تعذّر قراءة ترميز ملف CSV")
    raise ValueError(f"نوع ملف غير مدعوم: {ext}")


def read_database(cfg: dict) -> list[tuple]:
    from sqlalchemy import create_engine, text

    query = cfg["query"].strip().rstrip(";")
    if query.split(None, 1)[0].lower() not in ("select", "with"):
        raise ValueError("database.query must be a SELECT (the agent is read-only)")
    engine = create_engine(cfg["url"], pool_pre_ping=True)
    try:
        with engine.connect() as conn:
            result = conn.execute(text(query))
            keys = list(result.keys())
            m = _map_columns(keys, DEFAULT_COLUMNS) if len(keys) >= 4 else None
            rows = result.fetchall()
    finally:
        engine.dispose()
    if m:
        return [tuple(r[m[f]] for f in FIELDS) for r in rows]
    return [tuple(r[:4]) for r in rows]  # fall back to the documented column order


def newest_export(folder: Path) -> Path | None:
    files = [p for p in folder.iterdir()
             if p.is_file() and p.suffix.lower() in (".xlsx", ".csv") and not p.name.startswith(("~$", "."))]
    return max(files, key=lambda p: p.stat().st_mtime) if files else None


# --------------------------------------------------------------------------- local state

class StateStore:
    def __init__(self, path: Path):
        self.db = sqlite3.connect(path, check_same_thread=False)
        self.db.execute(
            "create table if not exists state (barcode text primary key, price real, qty integer,"
            " matched integer, synced_at real)"
        )
        self.db.commit()

    def load(self) -> dict[str, tuple]:
        return {b: (p, q, m, t) for b, p, q, m, t in
                self.db.execute("select barcode, price, qty, matched, synced_at from state")}

    def save(self, items: list[tuple]) -> None:  # (barcode, price, qty, matched)
        now = time.time()
        self.db.executemany(
            "insert or replace into state values (?,?,?,?,?)", [(*i, now) for i in items])
        self.db.commit()

    def in_stock_count(self) -> int:
        return self.db.execute("select count(*) from state where qty > 0 and matched = 1").fetchone()[0]

    def close(self) -> None:
        self.db.close()


# --------------------------------------------------------------------------- supabase

class SupabaseClient:
    def __init__(self, url: str, key: str):
        self.url = f"{url}/rest/v1/products"
        self.session = requests.Session()
        self.session.headers.update({
            "apikey": key, "Authorization": f"Bearer {key}",
            "Content-Type": "application/json", "Prefer": "return=representation",
        })

    def update_group(self, skus: list[str], values: dict) -> set[str]:
        """PATCH the products with these skus; returns the skus that exist."""
        in_list = "(" + ",".join('"' + s.replace('"', '""') + '"' for s in skus) + ")"
        for attempt in range(3):
            try:
                r = self.session.patch(self.url, params={"sku": f"in.{in_list}", "select": "sku"},
                                       data=json.dumps(values), timeout=30)
                if r.status_code >= 500:
                    raise requests.RequestException(f"HTTP {r.status_code}")
                if r.status_code >= 400:
                    raise RuntimeError(f"Supabase {r.status_code}: {r.text[:200]}")
                return {row["sku"] for row in r.json()}
            except requests.RequestException:
                if attempt == 2:
                    raise
                time.sleep(2 * (attempt + 1))
        return set()

    def fallback_category_id(self, name: str) -> str:
        """id of the ACTIVE fallback category called ``name``; created when there is none.

        Inactive categories are ignored on purpose: the migration 017 trigger forces products in a hidden
        category to is_active = false (the live "غير مصنف" from the POS import is hidden)."""
        base = self.url.rsplit("/", 1)[0]
        quoted = '"' + name.replace('"', '""') + '"'
        r = self.session.get(f"{base}/categories", params={
            "select": "id", "is_active": "eq.true", "or": f"(name.eq.{quoted},name_ar.eq.{quoted})", "limit": "1"}, timeout=30)
        if r.status_code >= 400:
            raise RuntimeError(f"Supabase {r.status_code}: {r.text[:200]}")
        rows = r.json()
        if rows:
            return rows[0]["id"]
        r = self.session.post(f"{base}/categories", data=json.dumps(
            {"name": name, "name_ar": name, "is_active": True}), timeout=30)
        if r.status_code >= 400:
            raise RuntimeError(f"Supabase {r.status_code}: {r.text[:200]}")
        return r.json()[0]["id"]

    def insert_products(self, payload: list[dict]) -> set[str]:
        """Insert new products (skus that already exist are ignored); returns the skus now present."""
        headers = {"Prefer": "resolution=ignore-duplicates,return=representation"}
        r = self.session.post(self.url, params={"on_conflict": "sku", "select": "sku"},
                              data=json.dumps(payload), headers=headers, timeout=60)
        if r.status_code >= 400:
            raise RuntimeError(f"Supabase {r.status_code}: {r.text[:200]}")
        return {row["sku"] for row in r.json()}

    def ping(self) -> None:
        r = self.session.get(self.url, params={"select": "sku", "limit": "1"}, timeout=15)
        if r.status_code >= 400:
            raise RuntimeError(f"Supabase {r.status_code}: {r.text[:200]}")


# --------------------------------------------------------------------------- engine

@dataclass
class SyncResult:
    ok: bool = True
    read: int = 0
    skipped: int = 0
    changed: int = 0
    updated: int = 0
    unmatched: int = 0
    inserted: int = 0
    deactivated: int = 0
    message: str = ""
    finished: datetime = field(default_factory=datetime.now)


class SyncEngine:
    def __init__(self, cfg: dict, base_dir: Path, client: SupabaseClient | None = None):
        self.cfg = cfg
        self.base = base_dir
        self.state = StateStore(base_dir / cfg["state_file"])
        self.client = client or SupabaseClient(cfg["supabase_url"], cfg["supabase_service_key"])
        self.lock = threading.Lock()
        self.last: SyncResult | None = None
        self.last_ok_time: datetime | None = None
        self.listeners: list[Callable[[], None]] = []

    # -- reading
    def read_source(self) -> list[tuple]:
        if self.cfg["mode"] == "database":
            return read_database(self.cfg["database"])
        folder = Path(self.cfg["folder"]["path"])
        f = newest_export(folder) if folder.is_dir() else None
        if f is None:
            raise FileNotFoundError(f"لا يوجد ملف .xlsx أو .csv في {folder}")
        log.info("Reading %s", f.name)
        return read_export_file(f, self.cfg["folder"]["columns"])

    # -- main
    def sync_now(self) -> SyncResult:
        if not self.lock.acquire(blocking=False):
            return SyncResult(ok=False, message="مزامنة قيد التنفيذ")
        try:
            res = self._sync()
        except Exception as e:  # report, never crash the agent
            log.error("Sync failed: %s", e)
            res = SyncResult(ok=False, message=str(e))
        finally:
            self.lock.release()
        res.finished = datetime.now()
        self.last = res
        if res.ok:
            self.last_ok_time = res.finished
        for cb in self.listeners:
            try:
                cb()
            except Exception:
                pass
        return res

    def _sync(self) -> SyncResult:
        t0 = time.time()
        rows, skipped = normalize_rows(self.read_source())
        if not rows:
            raise ValueError("المصدر لا يحتوي أي صفوف صالحة؛ تم إيقاف المزامنة")
        known = self.state.load()
        retry_after = self.cfg["retry_unmatched_minutes"] * 60
        now = time.time()

        changed = []
        for r in rows:
            old = known.get(r.barcode)
            if (old is None or old[0] != r.price or old[1] != r.qty
                    or (old[2] == 0 and now - old[3] > retry_after)):
                changed.append(r)

        # missing from a full export -> out of stock + hidden
        gone: list[Row] = []
        if self.cfg["deactivate_missing"]:
            current = {r.barcode for r in rows}
            live = [b for b, (_, q, m, _t) in known.items() if m == 1 and q > 0]
            gone_codes = [b for b in live if b not in current]
            if live and len(current) < self.cfg["missing_safety_ratio"] * len(known):
                raise ValueError(
                    f"الملف يحتوي {len(current)} صنف فقط مقابل {len(known)} معروف؛ "
                    "يبدو غير كامل، لم يتم تعطيل أي صنف")
            gone = [Row(b, "", known[b][0], 0) for b in gone_codes]

        # group by identical values -> one PATCH per group per chunk of skus
        groups: dict[tuple, list[str]] = defaultdict(list)
        for r in changed + gone:
            groups[(r.price, r.qty)].append(r.barcode)
        jobs = []
        for (price, qty), skus in groups.items():
            values = {"price": price, "stock_quantity": qty, "is_active": qty > 0, "stock_status": self._status(qty)}
            for i in range(0, len(skus), CHUNK):
                jobs.append((skus[i:i + CHUNK], values))

        matched: set[str] = set()
        with ThreadPoolExecutor(max_workers=8) as pool:
            for found in pool.map(lambda j: self.client.update_group(*j), jobs):
                matched |= found

        by_code = {r.barcode: r for r in changed + gone}

        # new barcodes -> insert under the fallback category so they appear in the app
        inserted: set[str] = set()
        new_rows = [by_code[c] for c in by_code
                    if c not in matched and (c not in known or known[c][2] == 0)]
        if new_rows and self.cfg["auto_insert_new"]:
            cat = self.client.fallback_category_id(self.cfg["fallback_category_name"])
            payload = [{
                "sku": r.barcode, "name": r.name or r.barcode, "name_ar": r.name or None,
                "category_id": cat, "price": r.price, "stock_quantity": r.qty,
                "stock_status": self._status(r.qty), "is_active": r.qty > 0,
            } for r in new_rows]
            for i in range(0, len(payload), 200):
                inserted |= self.client.insert_products(payload[i:i + 200])
            matched |= inserted
            log.info("Inserted %d new products into '%s'", len(inserted), self.cfg["fallback_category_name"])

        self.state.save([(c, by_code[c].price, by_code[c].qty, 1 if c in matched else 0) for c in by_code])
        unmatched = [c for c in by_code if c not in matched]
        if unmatched:
            log.warning("%d barcodes are not in Supabase: %s",
                        len(unmatched), ", ".join(unmatched[:5]) + (" ..." if len(unmatched) > 5 else ""))
        res = SyncResult(read=len(rows), skipped=skipped, changed=len(changed) + len(gone),
                         updated=len(matched) - len(inserted), inserted=len(inserted),
                         unmatched=len(unmatched), deactivated=len(gone),
                         message=f"تمت المزامنة خلال {time.time() - t0:.1f} ثانية")
        log.info("Sync ok: read=%d changed=%d updated=%d unmatched=%d hidden=%d",
                 res.read, res.changed, res.updated, res.unmatched, res.deactivated)
        return res

    def _status(self, qty: int) -> str:
        return "out_of_stock" if qty <= 0 else "low_stock" if qty <= self.cfg["low_stock_threshold"] else "in_stock"

    def in_stock_count(self) -> int:
        return self.state.in_stock_count()


# --------------------------------------------------------------------------- scheduling

class Runner:
    """Triggers engine.sync_now() on a timer (database mode) or on file changes (folder mode)."""

    def __init__(self, engine: SyncEngine):
        self.engine = engine
        self.stop_event = threading.Event()
        self.wakeup = threading.Event()
        self.observer = None
        self.thread = threading.Thread(target=self._loop, daemon=True)

    def start(self) -> None:
        cfg = self.engine.cfg
        if cfg["mode"] == "folder":
            self._watch(Path(cfg["folder"]["path"]))
        self.thread.start()

    def stop(self) -> None:
        self.stop_event.set()
        self.wakeup.set()
        if self.observer:
            self.observer.stop()

    def _watch(self, folder: Path) -> None:
        try:
            from watchdog.events import FileSystemEventHandler
            from watchdog.observers import Observer
        except ImportError:
            log.warning("watchdog not installed; folder mode falls back to polling")
            return
        if not folder.is_dir():
            log.error("Watch folder does not exist: %s", folder)
            return
        runner = self

        class Handler(FileSystemEventHandler):
            def _hit(self, path):
                p = Path(path)
                if p.suffix.lower() in (".xlsx", ".csv") and not p.name.startswith(("~$", ".")):
                    runner.wakeup.set()

            def on_created(self, e): self._hit(e.src_path)
            def on_modified(self, e): self._hit(e.src_path)
            def on_moved(self, e): self._hit(e.dest_path)

        self.observer = Observer()
        self.observer.schedule(Handler(), str(folder), recursive=False)
        self.observer.start()
        log.info("Watching %s", folder)

    def _interval(self) -> float:
        c = self.engine.cfg
        return c["database"]["poll_seconds"] if c["mode"] == "database" else c["folder"]["fallback_poll_seconds"]

    def _loop(self) -> None:
        self.engine.sync_now()
        while not self.stop_event.is_set():
            triggered = self.wakeup.wait(timeout=self._interval())
            if self.stop_event.is_set():
                return
            if triggered:
                self._settle()
            self.wakeup.clear()
            self.engine.sync_now()

    def _settle(self) -> None:
        """Debounce: wait until the export file stops growing (POS may still be writing)."""
        folder = Path(self.engine.cfg["folder"]["path"])
        last = None
        for _ in range(30):
            time.sleep(2)
            f = newest_export(folder) if folder.is_dir() else None
            sig = (f, f.stat().st_size) if f else None
            if sig == last:
                return
            last = sig


# --------------------------------------------------------------------------- misc

def acquire_single_instance():
    import socket

    s = socket.socket()
    try:
        s.bind(("127.0.0.1", 47653))
    except OSError:
        return None
    return s


def install_startup(enable: bool) -> None:
    import winreg  # Windows only

    key = winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Microsoft\Windows\CurrentVersion\Run",
                         0, winreg.KEY_SET_VALUE)
    if enable:
        exe = sys.executable if getattr(sys, "frozen", False) else f'"{sys.executable}" "{Path(__file__).resolve()}"'
        cmd = f'"{exe}" --minimized' if getattr(sys, "frozen", False) else f"{exe} --minimized"
        winreg.SetValueEx(key, APP_NAME, 0, winreg.REG_SZ, cmd)
    else:
        try:
            winreg.DeleteValue(key, APP_NAME)
        except FileNotFoundError:
            pass
    winreg.CloseKey(key)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=APP_NAME)
    ap.add_argument("--config", default=str(app_dir() / "config.json"))
    ap.add_argument("--once", action="store_true", help="sync once and exit")
    ap.add_argument("--headless", action="store_true", help="no window")
    ap.add_argument("--minimized", action="store_true", help="start in the tray")
    ap.add_argument("--install-startup", action="store_true")
    ap.add_argument("--remove-startup", action="store_true")
    args = ap.parse_args(argv)

    if args.install_startup or args.remove_startup:
        install_startup(args.install_startup)
        print("OK")
        return 0

    cfg_path = Path(args.config)
    base = cfg_path.resolve().parent
    try:
        cfg = load_config(cfg_path)
    except Exception as e:
        print(f"Config error ({cfg_path}): {e}", file=sys.stderr)
        if not (args.once or args.headless):
            try:
                import tkinter.messagebox as mb
                mb.showerror("مزامنة أسواق الطيبات", f"خطأ في ملف الإعدادات:\n{e}")
            except Exception:
                pass
        return 2
    setup_logging(base / cfg["log_file"])
    engine = SyncEngine(cfg, base)

    if args.once:
        res = engine.sync_now()
        print(json.dumps({k: v for k, v in res.__dict__.items() if k != "finished"}, ensure_ascii=False))
        return 0 if res.ok else 1

    lock = acquire_single_instance()
    if lock is None:
        log.error("Another instance is already running")
        return 3
    runner = Runner(engine)
    runner.start()
    if args.headless:
        try:
            while True:
                time.sleep(3600)
        except KeyboardInterrupt:
            runner.stop()
        return 0
    from gui import run_gui

    run_gui(engine, runner, start_minimized=args.minimized)
    runner.stop()
    return 0


if __name__ == "__main__":
    sys.exit(main())
