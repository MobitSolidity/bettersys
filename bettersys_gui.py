"""
bettersys (Python edition) - one-click graphical app.

A friendly, no-knowledge-required window:
  1. Click "Run Diagnostic Scan"
  2. Read the health score + plain-English findings
  3. Tick the safe fixes you want, click "Apply Selected Fixes"
  4. Optionally "Save Report" (HTML + JSON)

Built with Tkinter (bundled with Python) so there is nothing extra to
install for the GUI itself. Works offline.
"""

from __future__ import annotations

import os
import queue
import threading
import webbrowser
from datetime import datetime
from tkinter import (
    Tk, Frame, Label, Button, Text, Scrollbar, Canvas, BooleanVar,
    Checkbutton, messagebox, filedialog, StringVar, END, WORD, BOTH, X, Y,
    LEFT, RIGHT, TOP, BOTTOM, W, E, N, S, DISABLED, NORMAL, SUNKEN,
)
from tkinter import ttk

import engine
from engine import (
    Engine, APP_NAME, APP_VER, DEVELOPER, GITHUB, is_admin,
    SEV_CRITICAL, SEV_WARN, SEV_INFO, SEV_OK,
)

# ---- Theme ----------------------------------------------------------------
BG = "#0f1419"
CARD = "#1a2230"
FG = "#e6e6e6"
MUTED = "#8aa0b0"
ACCENT = "#3aa0ff"
SEV_COLORS = {
    SEV_CRITICAL: "#e74c3c",
    SEV_WARN: "#f39c12",
    SEV_INFO: "#3498db",
    SEV_OK: "#2ecc71",
}
FONT = ("Segoe UI", 10) if engine.IS_WINDOWS else ("DejaVu Sans", 10)
FONT_B = (FONT[0], 10, "bold")
FONT_H = (FONT[0], 18, "bold")
FONT_SCORE = (FONT[0], 46, "bold")


class App:
    def __init__(self, root: Tk):
        self.root = root
        self.engine = Engine(log_callback=self._engine_log)
        self.fix_vars: dict[str, BooleanVar] = {}
        self.fix_checks: dict[str, Checkbutton] = {}
        self.worker: threading.Thread | None = None
        self.msg_q: "queue.Queue[tuple]" = queue.Queue()
        self._build_ui()
        self.root.after(80, self._drain_queue)

    # -- UI construction ---------------------------------------------------
    def _build_ui(self):
        r = self.root
        r.title(f"{APP_NAME} {APP_VER}")
        r.configure(bg=BG)
        r.geometry("980x680")
        r.minsize(820, 560)

        # Header
        header = Frame(r, bg=BG)
        header.pack(fill=X, padx=18, pady=(16, 6))
        Label(header, text=f"{APP_NAME}", font=FONT_H, bg=BG, fg=FG).pack(side=LEFT)
        Label(header, text=f"  {APP_VER}", font=FONT, bg=BG, fg=MUTED).pack(
            side=LEFT, anchor=S, pady=(0, 4))
        admin = "Administrator" if is_admin() else "Standard user"
        Label(header, text=admin, font=FONT, bg=BG,
              fg=(SEV_COLORS[SEV_OK] if is_admin() else MUTED)).pack(side=RIGHT)

        Label(r, text="Safe, transparent, offline PC health check — no expertise needed.",
              font=FONT, bg=BG, fg=MUTED).pack(fill=X, padx=18, anchor=W)

        # Top row: score card + actions
        top = Frame(r, bg=BG)
        top.pack(fill=X, padx=18, pady=12)

        score_card = Frame(top, bg=CARD)
        score_card.pack(side=LEFT, fill=Y, ipadx=10, ipady=6)
        Label(score_card, text="Health Score", font=FONT, bg=CARD, fg=MUTED).pack(
            pady=(10, 0))
        self.score_lbl = Label(score_card, text="--", font=FONT_SCORE, bg=CARD, fg=MUTED)
        self.score_lbl.pack()
        self.counts_lbl = Label(score_card, text="Run a scan to begin",
                                font=FONT, bg=CARD, fg=MUTED)
        self.counts_lbl.pack(pady=(0, 10), padx=14)

        actions = Frame(top, bg=BG)
        actions.pack(side=LEFT, fill=BOTH, expand=True, padx=(16, 0))

        self.scan_btn = self._big_button(
            actions, "▶  Run Diagnostic Scan", self.on_scan, ACCENT)
        self.scan_btn.pack(fill=X, pady=(4, 8))

        self.fix_btn = self._big_button(
            actions, "✔  Apply Selected Fixes", self.on_apply_fixes, "#2ecc71")
        self.fix_btn.pack(fill=X, pady=4)
        self._set_state(self.fix_btn, DISABLED)

        rep_row = Frame(actions, bg=BG)
        rep_row.pack(fill=X, pady=4)
        self.report_btn = self._big_button(
            rep_row, "💾  Save Report", self.on_save_report, "#5a6678")
        self.report_btn.pack(side=LEFT, fill=X, expand=True, padx=(0, 4))
        self._set_state(self.report_btn, DISABLED)
        self.cancel_btn = self._big_button(
            rep_row, "■  Cancel", self.on_cancel, "#c0392b")
        self.cancel_btn.pack(side=LEFT, fill=X, expand=True, padx=(4, 0))
        self._set_state(self.cancel_btn, DISABLED)

        # Progress bar
        self.progress = ttk.Progressbar(r, mode="determinate", maximum=100)
        self.progress.pack(fill=X, padx=18)
        self.status = StringVar(value="Ready.")
        Label(r, textvariable=self.status, font=FONT, bg=BG, fg=MUTED,
              anchor=W).pack(fill=X, padx=18, pady=(2, 6))

        # Notebook: Findings / Safe Fixes / Log
        style = ttk.Style()
        try:
            style.theme_use("clam")
        except Exception:
            pass
        style.configure("TNotebook", background=BG, borderwidth=0)
        style.configure("TNotebook.Tab", padding=(16, 8), font=FONT_B)

        nb = ttk.Notebook(r)
        nb.pack(fill=BOTH, expand=True, padx=18, pady=(0, 6))

        # Findings tab
        self.findings_frame = Frame(nb, bg=BG)
        nb.add(self.findings_frame, text="Findings")
        self._build_findings_area(self.findings_frame)

        # Fixes tab
        self.fixes_frame = Frame(nb, bg=BG)
        nb.add(self.fixes_frame, text="Safe Fixes")
        self._build_fixes_area(self.fixes_frame)

        # Log tab
        log_frame = Frame(nb, bg=BG)
        nb.add(log_frame, text="Log")
        self.log_text = Text(log_frame, bg="#0b0f14", fg="#9fe0a0", font=("Consolas", 9)
                             if engine.IS_WINDOWS else ("monospace", 9),
                             wrap=WORD, relief="flat", borderwidth=0)
        log_sb = Scrollbar(log_frame, command=self.log_text.yview)
        self.log_text.configure(yscrollcommand=log_sb.set, state=DISABLED)
        log_sb.pack(side=RIGHT, fill=Y)
        self.log_text.pack(fill=BOTH, expand=True)

        # Footer
        Label(r, text=f"by {DEVELOPER}  ·  {GITHUB}  ·  works fully offline",
              font=("Segoe UI", 8) if engine.IS_WINDOWS else ("DejaVu Sans", 8),
              bg=BG, fg=MUTED).pack(side=BOTTOM, pady=4)

    def _big_button(self, parent, text, cmd, color):
        b = Button(parent, text=text, command=cmd, font=FONT_B,
                   bg=color, fg="white", activebackground=color,
                   activeforeground="white", relief="flat", bd=0,
                   padx=14, pady=12, cursor="hand2")
        return b

    def _set_state(self, widget, state):
        try:
            widget.configure(state=state)
        except Exception:
            pass

    def _build_findings_area(self, parent):
        # Scrollable canvas holding finding cards.
        self.f_canvas = Canvas(parent, bg=BG, highlightthickness=0)
        sb = Scrollbar(parent, command=self.f_canvas.yview)
        self.f_inner = Frame(self.f_canvas, bg=BG)
        self.f_inner.bind(
            "<Configure>",
            lambda e: self.f_canvas.configure(scrollregion=self.f_canvas.bbox("all")))
        self._inner_id = self.f_canvas.create_window((0, 0), window=self.f_inner, anchor="nw")
        self.f_canvas.bind(
            "<Configure>",
            lambda e: self.f_canvas.itemconfig(self._inner_id, width=e.width))
        self.f_canvas.configure(yscrollcommand=sb.set)
        sb.pack(side=RIGHT, fill=Y)
        self.f_canvas.pack(side=LEFT, fill=BOTH, expand=True)
        # Mouse wheel scroll
        self.f_canvas.bind_all("<MouseWheel>", self._on_wheel)
        self.f_canvas.bind_all("<Button-4>", lambda e: self.f_canvas.yview_scroll(-1, "units"))
        self.f_canvas.bind_all("<Button-5>", lambda e: self.f_canvas.yview_scroll(1, "units"))

        self._placeholder = Label(
            self.f_inner,
            text="\n\nClick “▶  Run Diagnostic Scan” to check your PC.\n"
                 "Everything runs locally and offline — nothing is uploaded.\n",
            font=FONT, bg=BG, fg=MUTED, justify="center")
        self._placeholder.pack(pady=40)

    def _on_wheel(self, event):
        self.f_canvas.yview_scroll(int(-1 * (event.delta / 120)), "units")

    def _build_fixes_area(self, parent):
        intro = Label(
            parent,
            text="Tick the safe fixes you want, then click “Apply Selected Fixes”. "
                 "You choose every change. Nothing runs until you approve it.",
            font=FONT, bg=BG, fg=MUTED, wraplength=900, justify="left")
        intro.pack(fill=X, padx=10, pady=(10, 6), anchor=W)

        holder = Frame(parent, bg=BG)
        holder.pack(fill=BOTH, expand=True, padx=10)
        for fix in self.engine.available_fixes():
            var = BooleanVar(value=False)
            self.fix_vars[fix.key] = var
            card = Frame(holder, bg=CARD)
            card.pack(fill=X, pady=5)
            cb = Checkbutton(card, variable=var, text=fix.title, font=FONT_B,
                             bg=CARD, fg=FG, selectcolor=CARD, activebackground=CARD,
                             activeforeground=FG, anchor=W)
            cb.pack(fill=X, padx=10, pady=(8, 0), anchor=W)
            self.fix_checks[fix.key] = cb
            desc = fix.description
            Label(card, text=desc, font=FONT, bg=CARD, fg=MUTED,
                  wraplength=880, justify="left", anchor=W).pack(
                fill=X, padx=32, pady=(0, 4), anchor=W)
            tags = []
            if fix.needs_admin:
                tags.append("needs Administrator")
            if fix.warning:
                tags.append("⚠ " + fix.warning)
            if tags:
                Label(card, text="  ·  ".join(tags), font=FONT, bg=CARD,
                      fg=SEV_COLORS[SEV_WARN], wraplength=880, justify="left",
                      anchor=W).pack(fill=X, padx=32, pady=(0, 8), anchor=W)
            else:
                Label(card, text="", bg=CARD).pack(pady=(0, 4))

    # -- engine log bridge -------------------------------------------------
    def _engine_log(self, message: str, level: str):
        self.msg_q.put(("log", f"[{level}] {message}"))

    # -- scan --------------------------------------------------------------
    def on_scan(self):
        if self.worker and self.worker.is_alive():
            return
        self._clear_findings()
        self._set_state(self.scan_btn, DISABLED)
        self._set_state(self.fix_btn, DISABLED)
        self._set_state(self.report_btn, DISABLED)
        self._set_state(self.cancel_btn, NORMAL)
        self.progress["value"] = 0
        self.status.set("Scanning…")
        self.score_lbl.configure(text="…", fg=MUTED)

        def progress_cb(pct, label):
            self.msg_q.put(("progress", (pct, label)))

        def work():
            try:
                self.engine.run_scan(progress=progress_cb)
                self.msg_q.put(("scan_done", None))
            except Exception as exc:  # safety net
                self.msg_q.put(("error", f"Scan failed: {exc}"))

        self.worker = threading.Thread(target=work, daemon=True)
        self.worker.start()

    def on_cancel(self):
        self.engine.cancel()
        self.status.set("Cancelling…")
        self._set_state(self.cancel_btn, DISABLED)

    # -- fixes -------------------------------------------------------------
    def on_apply_fixes(self):
        if self.worker and self.worker.is_alive():
            return
        selected = [f for f in self.engine.available_fixes()
                    if self.fix_vars[f.key].get()]
        if not selected:
            messagebox.showinfo(APP_NAME, "Tick at least one fix to apply.")
            return
        names = "\n  • ".join(f.title for f in selected)
        warns = [f.warning for f in selected if f.warning]
        warn_txt = ("\n\nNote:\n  • " + "\n  • ".join(warns)) if warns else ""
        if not messagebox.askyesno(
                APP_NAME,
                f"Apply these {len(selected)} fix(es)?\n\n  • {names}{warn_txt}"):
            return

        self._set_state(self.scan_btn, DISABLED)
        self._set_state(self.fix_btn, DISABLED)
        self._set_state(self.cancel_btn, DISABLED)
        self.status.set("Applying fixes…")
        self.progress["value"] = 0

        def work():
            done = []
            n = len(selected)
            for i, fix in enumerate(selected):
                self.msg_q.put(("progress", (int(i / n * 100), f"Applying: {fix.title}")))
                self.engine.log(f"Applying fix: {fix.title}")
                try:
                    if fix.runner:
                        result = fix.runner(lambda m: self.msg_q.put(("log", m)))
                    else:
                        result = "No action implemented."
                    done.append(f"✔ {fix.title}: {result}")
                    self.engine.log(f"Fix OK: {fix.title} - {result}")
                except Exception as exc:
                    done.append(f"✖ {fix.title}: failed ({exc})")
                    self.engine.log(f"Fix FAILED: {fix.title} - {exc}", "ERROR")
            self.msg_q.put(("progress", (100, "Fixes complete")))
            self.msg_q.put(("fixes_done", done))

        self.worker = threading.Thread(target=work, daemon=True)
        self.worker.start()

    # -- report ------------------------------------------------------------
    def on_save_report(self):
        if not self.engine.findings:
            messagebox.showinfo(APP_NAME, "Run a scan first.")
            return
        stamp = datetime.now().strftime("%Y-%m-%d_%H%M%S")
        path = filedialog.asksaveasfilename(
            title="Save report",
            defaultextension=".html",
            initialfile=f"{APP_NAME}_report_{stamp}.html",
            filetypes=[("HTML report", "*.html"), ("JSON report", "*.json")])
        if not path:
            return
        try:
            if path.lower().endswith(".json"):
                self.engine.export_json(path)
            else:
                self.engine.export_html(path)
                # also write JSON next to it for automation
                self.engine.export_json(os.path.splitext(path)[0] + ".json")
                webbrowser.open("file://" + os.path.abspath(path))
            self.status.set(f"Report saved: {path}")
            messagebox.showinfo(APP_NAME, f"Report saved:\n{path}")
        except Exception as exc:
            messagebox.showerror(APP_NAME, f"Could not save report:\n{exc}")

    # -- queue pump (keeps UI responsive from worker threads) -------------
    def _drain_queue(self):
        try:
            while True:
                kind, payload = self.msg_q.get_nowait()
                if kind == "progress":
                    pct, label = payload
                    self.progress["value"] = pct
                    self.status.set(label)
                elif kind == "log":
                    self._append_log(payload)
                elif kind == "scan_done":
                    self._render_findings()
                    self._finish_scan()
                elif kind == "fixes_done":
                    self._after_fixes(payload)
                elif kind == "error":
                    messagebox.showerror(APP_NAME, payload)
                    self._finish_scan()
        except queue.Empty:
            pass
        self.root.after(80, self._drain_queue)

    def _append_log(self, text: str):
        self.log_text.configure(state=NORMAL)
        self.log_text.insert(END, text + "\n")
        self.log_text.see(END)
        self.log_text.configure(state=DISABLED)

    def _finish_scan(self):
        self._set_state(self.scan_btn, NORMAL)
        self._set_state(self.cancel_btn, DISABLED)
        if self.engine.findings:
            self._set_state(self.fix_btn, NORMAL)
            self._set_state(self.report_btn, NORMAL)

    def _after_fixes(self, results):
        self._set_state(self.scan_btn, NORMAL)
        self._set_state(self.fix_btn, NORMAL)
        self._set_state(self.report_btn, NORMAL)
        self.status.set("Fixes complete. Consider re-scanning.")
        messagebox.showinfo(APP_NAME, "Results:\n\n" + "\n".join(results))

    # -- findings rendering ------------------------------------------------
    def _clear_findings(self):
        for w in self.f_inner.winfo_children():
            w.destroy()

    def _render_findings(self):
        self._clear_findings()
        score = self.engine.health_score
        color = (SEV_COLORS[SEV_OK] if score >= 80
                 else SEV_COLORS[SEV_WARN] if score >= 50
                 else SEV_COLORS[SEV_CRITICAL])
        self.score_lbl.configure(text=str(score), fg=color)
        c = self.engine.severity_counts()
        self.counts_lbl.configure(
            text=f"Critical {c[SEV_CRITICAL]}  ·  Warn {c[SEV_WARN]}  ·  "
                 f"OK {c[SEV_OK]}")

        order = {SEV_CRITICAL: 0, SEV_WARN: 1, SEV_INFO: 2, SEV_OK: 3}
        for f in sorted(self.engine.findings, key=lambda x: order[x.severity]):
            card = Frame(self.f_inner, bg=CARD)
            card.pack(fill=X, padx=6, pady=4)
            top = Frame(card, bg=CARD)
            top.pack(fill=X, padx=10, pady=(8, 0))
            badge = Label(top, text=f" {f.severity} ", bg=SEV_COLORS[f.severity],
                          fg="white", font=FONT_B)
            badge.pack(side=LEFT)
            Label(top, text="  " + f.category, font=FONT_B, bg=CARD, fg=FG).pack(
                side=LEFT)
            Label(card, text=f.message, font=FONT, bg=CARD, fg=FG,
                  wraplength=860, justify="left", anchor=W).pack(
                fill=X, padx=12, pady=(2, 0), anchor=W)
            if f.recommendation:
                Label(card, text="→ " + f.recommendation, font=FONT, bg=CARD,
                      fg=MUTED, wraplength=860, justify="left", anchor=W).pack(
                    fill=X, padx=12, pady=(0, 8), anchor=W)
            else:
                Label(card, text="", bg=CARD).pack(pady=(0, 4))


def main():
    root = Tk()
    App(root)
    root.mainloop()


if __name__ == "__main__":
    main()
