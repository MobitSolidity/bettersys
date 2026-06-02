# SystemTuneUp

A safe, transparent **Windows** performance diagnostic & optimizer with a modern
**graphical interface (GUI)**. It finds the *real, well-documented* causes of
"my PC is slow for no reason" and applies only **safe, reversible** fixes —
no snake-oil registry hacks, no fake "max speed" button.

> **Honest note:** No software makes a computer reach "its highest speed." Real speedups
> come from removing genuine bottlenecks (low disk space, boot bloat, a failing/slow drive,
> too little RAM). This tool finds those and fixes the ones software *can* safely fix —
> and clearly tells you when the real fix is a hardware upgrade.

---

## 🖥️ Graphical Mode (recommended)

The GUI is a native Windows **WPF** app — no installs, no dependencies (uses the
.NET Framework built into Windows 10/11).

**How to launch:**
1. Download the `SystemTuneUp` folder.
2. Double-click **`Launch-GUI.bat`** (or right-click `SystemTuneUp-GUI.ps1` → *Run with PowerShell*).
3. Approve the **UAC / Administrator** prompt (required for SMART, drive optimize, etc.).
4. Click **“Run Diagnostic Scan.”**
5. Review the dashboard, tick the safe fixes you want, click **“Apply Selected Fixes.”**

### What the window shows
- **Summary cards:** Critical issues · Warnings · Healthy checks · overall **Health Score**
- **Diagnostic Results** table: status, category, and a plain-English finding for each check
- **Safe Optimizations** panel: checkboxes to pick exactly which fixes to apply
- **Live progress bar + status text** while scanning/fixing
- **Open Log** button to view the full timestamped log

---

## What it checks (and why)

| # | Check | Why it matters |
|---|-------|----------------|
| 1 | **System overview** | Uptime (long uptimes leak memory), RAM size |
| 2 | **Disk health (SMART)** | A failing drive is the #1 cause of mysterious slowness/freezes |
| 3 | **Disk space** | Below ~10–15% free badly degrades performance |
| 4 | **Disk speed benchmark** | Detects slow/dying drives; flags HDD→SSD upgrade opportunity |
| 5 | **Memory pressure** | High RAM use → disk paging → slowdowns |
| 6 | **Startup programs** | Boot bloat slows startup and steals resources |
| 7 | **Power plan** | "Power saver" throttles your CPU |
| 8 | **Windows Update status** | Pending reboots cause instability/slowness |

## Safe fixes (each is a checkbox you choose; all logged & reversible)

- 🧹 **Clean temp files & Recycle Bin** (temp, Windows Update cache, INetCache)
- 🌐 **Flush DNS cache** (helps "slow internet" feel)
- ⚡ **Disable Power Saver** → set Balanced
- 💽 **Optimize drives** — TRIM for SSDs, defrag for HDDs (Windows picks correctly per drive)
- 🧰 **DISM component cleanup**
- 🩹 **Repair system files** — `SFC /scannow`

Everything is logged to `C:\ProgramData\SystemTuneUp\SystemTuneUp_<timestamp>.log`.

---

## Files

| File | Purpose |
|------|---------|
| `SystemTuneUp-GUI.ps1` | **Graphical app** (WPF). The main program. |
| `Launch-GUI.bat` | Double-click launcher for the GUI (auto-elevates). |
| `SystemTuneUp.ps1` | Original command-line version (still included for power users / automation). |
| `Run-AsAdmin.bat` | Launcher for the command-line version. |
| `README.md` | This file. |

### Command-line version (optional)
```powershell
.\SystemTuneUp.ps1            # scan only, no changes
.\SystemTuneUp.ps1 -Mode Fix  # scan, then ask before each fix
.\SystemTuneUp.ps1 -Mode Auto # scan and auto-apply safe fixes
```

## Requirements
- Windows 10 or Windows 11
- **Run as Administrator** (the GUI requests this automatically)
- .NET Framework + PowerShell 5.1 (both built into Windows). PowerShell 7 also works.

## Safety & transparency
- **Reversible only.** No registry "tweaks," no service disabling, no deleting user files.
- **You choose every fix** via checkboxes before anything runs.
- **Startup apps are listed, not auto-disabled** — use Task Manager > Startup to disable.
- **Everything is logged** with timestamps.
- If a drive is **UNHEALTHY** or RAM is too low, the tool says so plainly: that's hardware —
  back up your data and upgrade. No software can fix failing hardware.

## What it deliberately does NOT do
- ❌ No registry "optimization" (high risk, little/no real benefit)
- ❌ No disabling Windows services (can break features)
- ❌ No "RAM booster" tricks (counterproductive — Windows manages RAM well)
- ❌ No promises of "maximum speed"

---

*Last updated: 2026-06-02*
