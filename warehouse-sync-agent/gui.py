"""Arabic status window + system tray for the sync agent."""

from __future__ import annotations

import threading
import tkinter as tk
from tkinter import ttk

from sync_agent import APP_NAME, memory_log

NAVY = "#1B2A49"
RED = "#D62839"
MODE_LABEL = {"database": "قاعدة بيانات نقطة البيع (قراءة فقط)", "folder": "مراقبة مجلد التصدير"}


def _tray_image():
    from PIL import Image, ImageDraw

    img = Image.new("RGB", (64, 64), NAVY)
    ImageDraw.Draw(img).ellipse((14, 14, 50, 50), fill=RED)
    return img


def run_gui(engine, runner, start_minimized: bool = False) -> None:
    root = tk.Tk()
    root.title("مزامنة أسواق الطيبات")
    root.geometry("560x520")
    root.configure(bg="#F4F5F8")
    try:
        root.tk.call("tk", "scaling", 1.2)
    except tk.TclError:
        pass

    font = ("Segoe UI", 11)
    head = tk.Label(root, text="مزامنة المخزون مع التطبيق", bg=NAVY, fg="white",
                    font=("Segoe UI", 15, "bold"), pady=12)
    head.pack(fill="x")

    card = tk.Frame(root, bg="white", padx=16, pady=12)
    card.pack(fill="x", padx=14, pady=12)
    vars_ = {k: tk.StringVar(value="—") for k in ("mode", "last", "stock", "result")}
    for i, (key, title) in enumerate((("mode", "وضع الاتصال"), ("last", "آخر مزامنة"),
                                      ("stock", "أصناف متوفرة"), ("result", "النتيجة"))):
        tk.Label(card, text=title + ":", bg="white", font=("Segoe UI", 11, "bold"), anchor="e") \
            .grid(row=i, column=1, sticky="e", pady=3, padx=(8, 0))
        tk.Label(card, textvariable=vars_[key], bg="white", font=font, anchor="e", justify="right",
                 wraplength=330).grid(row=i, column=0, sticky="e", pady=3)
    card.columnconfigure(0, weight=1)
    vars_["mode"].set(MODE_LABEL[engine.cfg["mode"]])

    btn = tk.Button(root, text="مزامنة الآن", font=("Segoe UI", 12, "bold"), bg=RED, fg="white",
                    activebackground="#B01E2D", activeforeground="white", relief="flat", pady=8)
    btn.pack(fill="x", padx=14)

    tk.Label(root, text="سجل الأحداث والأخطاء", bg="#F4F5F8", font=("Segoe UI", 10, "bold"),
             anchor="e").pack(fill="x", padx=14, pady=(12, 2))
    logbox = tk.Text(root, height=10, font=("Consolas", 9), state="disabled", wrap="word")
    logbox.pack(fill="both", expand=True, padx=14, pady=(0, 14))

    def do_sync():
        btn.config(state="disabled", text="جارٍ المزامنة…")
        threading.Thread(target=engine.sync_now, daemon=True).start()

    btn.config(command=do_sync)

    def refresh():
        res = engine.last
        if res:
            vars_["last"].set(engine.last_ok_time.strftime("%Y-%m-%d  %H:%M:%S") if engine.last_ok_time else "لم تنجح بعد")
            if res.ok:
                vars_["result"].set(f"{res.message} — قراءة {res.read}، محدَّث {res.updated}، "
                                    f"غير موجود في التطبيق {res.unmatched}")
            else:
                vars_["result"].set("فشل: " + res.message)
        try:
            vars_["stock"].set(str(engine.in_stock_count()))
        except Exception:
            pass
        btn.config(state="normal", text="مزامنة الآن")
        logbox.config(state="normal")
        logbox.delete("1.0", "end")
        logbox.insert("end", "\n".join(memory_log.lines))
        logbox.see("end")
        logbox.config(state="disabled")

    engine.listeners.append(lambda: root.after(0, refresh))
    root.after(2000, refresh)

    # ---- tray (optional)
    tray = None

    def show():
        root.after(0, lambda: (root.deiconify(), root.lift()))

    def quit_all():
        if tray:
            tray.stop()
        root.after(0, root.destroy)

    try:
        import pystray

        menu = pystray.Menu(
            pystray.MenuItem("فتح النافذة", lambda *_: show(), default=True),
            pystray.MenuItem("مزامنة الآن", lambda *_: threading.Thread(target=engine.sync_now, daemon=True).start()),
            pystray.MenuItem("خروج", lambda *_: quit_all()),
        )
        tray = pystray.Icon(APP_NAME, _tray_image(), "مزامنة أسواق الطيبات", menu)
        tray.run_detached()
        root.protocol("WM_DELETE_WINDOW", root.withdraw)  # close button hides to tray
    except Exception:
        tray = None  # no tray available: closing the window exits

    if start_minimized and tray:
        root.withdraw()
    root.mainloop()
