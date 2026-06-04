# bettersys — Python edition (v4.0)

A **safe, transparent, fully offline** PC health checker & optimizer that
**ordinary people can use with one click** — no technical knowledge required.

- **Developer:** mobitmaster
- **GitHub:** https://github.com/MobitSolidity

> **Honest note:** No program makes a computer reach "maximum speed." Real
> speedups come from removing genuine bottlenecks (low disk space, boot bloat,
> a slow/failing drive, too little RAM, overheating). bettersys finds those and
> applies only the **safe** fixes software can actually do — and tells you
> plainly when the real fix is a hardware upgrade.

---

## ✅ The easiest way to run it (pick ONE)

You do **not** need to understand any code. Choose whichever suits you:

### Option A — Run it right now (no build)
- **Windows:** double-click **`Run-bettersys.bat`**
- **Linux / macOS:** run **`./run-bettersys.sh`**

The launcher checks that Python is present and quietly installs one tiny
helper (`psutil`) the first time. After that it works **offline**.
> If Python isn't installed, get it from https://www.python.org/downloads/
> and tick **"Add python.exe to PATH"** during setup.

### Option B — Make a single portable `bettersys.exe` (Windows)
1. Double-click **`Build-EXE.bat`**.
2. Wait ~1 minute. It produces **`dist\bettersys.exe`**.
3. Double-click **`bettersys.exe`** — it runs **offline**, needs **no Python**,
   and auto-asks for Administrator (so it can do the full set of checks/fixes).

You can copy that single `.exe` to a USB stick and run it on any Windows 10/11 PC.

---

## 🖱️ How to use (3 steps)

1. Click **“▶ Run Diagnostic Scan.”**
2. Read your **Health Score** and the plain-English findings (color-coded:
   🔴 Critical, 🟠 Warning, 🔵 Info, 🟢 OK).
3. Open the **Safe Fixes** tab, tick the ones you want, click
   **“✔ Apply Selected Fixes.”** (Optionally **“💾 Save Report”** to export
   a shareable HTML + JSON report.)

Every change is **your choice** — nothing runs until you approve it, and
everything is logged.

---

## 🔍 What it checks (offline)

System overview & uptime · CPU load (3-sample average) · Memory & swap pressure ·
Disk space · Disk read/write speed benchmark · Top CPU/RAM processes ·
Startup programs (Run keys + Startup folders) · Network adapters ·
Battery · Temperature sensors · Windows power plan ·
Pending reboot/updates · Antivirus/Defender status.

Checks that only make sense on Windows (power plan, Defender, etc.) are shown as
informational on Linux/macOS, so the app never crashes on the "wrong" OS.

## 🛠️ Safe fixes (you tick the ones you want)

| Fix | What it does |
|-----|--------------|
| 🧹 Clean temporary files | Empties temp folders + Recycle Bin (Windows rebuilds what it needs) |
| 🔄 Flush DNS cache | Clears cached DNS lookups (rebuilds itself) — *Windows* |
| ⚡ Disable Power Saver | Switches the power plan to **Balanced** so the CPU isn't throttled — *Windows* |
| 🖼️ Rebuild icon/thumbnail cache | Deletes the thumbnail cache; Explorer rebuilds it — *Windows* |
| 💽 Optimize drives | Runs Windows drive optimization: **TRIM** for SSDs, defrag for HDDs — *Windows (admin)* |

> All fixes are reversible or self-rebuilding. The app warns you about any fix
> that needs Administrator before it runs.

---

## 📂 Files in this folder

| File | Purpose |
|------|---------|
| `bettersys_gui.py` | The graphical app (Tkinter). **The main program.** |
| `engine.py` | The diagnostic + fix engine (also runs as a CLI for power users). |
| `Run-bettersys.bat` | **Windows:** double-click to run directly. |
| `run-bettersys.sh` | **Linux/macOS:** run directly (`--cli` for a text-mode scan). |
| `Build-EXE.bat` | **Windows:** double-click to build the portable `bettersys.exe`. |
| `bettersys.spec` | PyInstaller build recipe (used by `Build-EXE.bat`). |
| `version_info.txt` | Version metadata embedded into the `.exe`. |
| `bettersys.ico` | App icon embedded into the `.exe`. |
| `requirements.txt` | The single dependency: `psutil`. |

### Power-user CLI
```bash
python engine.py            # full scan, prints findings
python engine.py --fast     # skip the disk benchmark (~faster)
python engine.py --report   # scan + write HTML & JSON reports to the log folder
```

Logs and reports are saved to:
- **Windows:** `C:\ProgramData\bettersys\`
- **Linux/macOS:** `~/.bettersys/`

---

## ✅ Requirements
- **To run directly:** Python 3.9+ (Tkinter is bundled with the official
  Windows/macOS installers). One auto-installed dependency: `psutil`.
- **To build the `.exe`:** internet **only the first time** (to fetch PyInstaller
  + psutil). The finished `bettersys.exe` then runs **completely offline**.

## 🔒 Safety & transparency
- You choose every fix via checkboxes; nothing destructive runs without consent.
- Startup apps are **listed, not auto-disabled**.
- Everything is logged with timestamps; reports export as HTML + JSON.
- No registry "optimization", no fake "RAM boosters", no "maximum speed" promises.

*bettersys v4.0 (Python edition) — by mobitmaster — https://github.com/MobitSolidity*
