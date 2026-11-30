# Altaibat Warehouse Sync Agent / دليل التركيب

يزامن كميات وأسعار نقطة البيع مع جدول `products` في Supabase تلقائياً، فتختفي الأصناف
غير المتوفرة من التطبيق (`is_active = stock_quantity > 0`).

## How it works
- Products are matched by `sku` (= POS barcode). **New barcodes are inserted automatically** into the
  active fallback category `fallback_category_name` (default "عام / غير مصنف", created if missing; the
  existing "غير مصنف" is hidden, so it is deliberately not used) with `is_active = stock_quantity > 0`, so new arrivals show up in the app.
  Recategorise them later in the admin dashboard. Set `auto_insert_new: false` to only update existing items
  (unknown barcodes are then logged and retried hourly). Keep that category active: the DB trigger
  from migration 017 hides products of inactive categories.
- Delta sync: price/quantity per barcode is cached in `sync_state.sqlite`; only changed rows are sent.
- Sets `price`, `stock_quantity`, `is_active`, and `stock_status` (low ≤ `low_stock_threshold`).
- Rows with no barcode, price ≤ 0, or a non-numeric quantity are skipped (same junk-row rule as `import_products.py`).
- `deactivate_missing: true`: barcodes that vanish from a **full** export are set to 0 / hidden.
  Safety: if the export holds fewer than `missing_safety_ratio` (50%) of the known items it is treated
  as partial, the sync fails and nothing is hidden.
- Products in hidden categories (e.g. tobacco) stay hidden — the DB trigger from migration 017 enforces it.

## Setup on the store PC (التركيب)
1. On any Windows PC with Python: double-click `build_exe.bat` → `dist\AltaibatSync.exe`.
2. Copy the `dist` folder to the store PC (e.g. `C:\AltaibatSync\`).
3. Copy `config.example.json` → `config.json` and fill in:
   - `supabase_url`, `supabase_service_key` (Project Settings → API → **service_role**; keep it secret, never commit `config.json`).
   - `mode`: `"folder"` or `"database"`.
   - **folder**: `folder.path` = where the POS drops its export (e.g. `C:\AltaibatPOS\Exports`).
     Needs a header row with barcode / name / price / quantity; Arabic or English names are matched
     through `folder.columns` (add your POS's exact header names there). `.xlsx` and `.csv` supported;
     the newest file in the folder is used.
   - **database**: `database.url` (SQLAlchemy URL) and a `SELECT` returning `barcode, name, price, stock_quantity`.
     Use a **read-only** DB user. Examples:
     - SQL Server: `mssql+pyodbc://user:pass@SERVER/DB?driver=ODBC+Driver+17+for+SQL+Server` (install the Microsoft ODBC driver)
     - MySQL: `mysql+pymysql://user:pass@host/db`
     - SQLite: `sqlite:///C:/POS/pos.db`
4. Run `AltaibatSync.exe` once to test (window shows mode, last sync, in-stock count, log), then run
   `install_startup.bat` so it starts with Windows, minimized to the tray. Closing the window hides it to the tray;
   quit from the tray menu.

Command line: `AltaibatSync.exe --once` (single sync, exit code 0/1), `--headless`, `--remove-startup`.

## Tests
```
pip install -r requirements-dev.txt
pytest tests
```
Tests run against a mock PostgREST server shaped like `products` (no real Supabase writes).
