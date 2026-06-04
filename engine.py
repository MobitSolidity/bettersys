"""
bettersys (Python edition) - diagnostic & safe-fix engine.

A safe, transparent, OFFLINE performance diagnostic & optimizer.

Design principles (ported from the original bettersys v3.1):
  * Diagnose first. Nothing destructive runs without explicit consent.
  * Everything is logged to a timestamped log file.
  * No snake-oil registry hacks. Only changes with a documented benefit.
  * Clear findings show WHAT is slow and WHY.

This module is GUI-independent and fully importable, so it can be tested
headlessly. It uses only the Python standard library plus `psutil`.

Works on Windows (full feature set) and degrades gracefully on Linux/macOS.
"""

from __future__ import annotations

import datetime as _dt
import html as _html
import json as _json
import os
import platform
import shutil
import socket
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass, field, asdict
from typing import Callable, Dict, List, Optional

try:
    import psutil  # type: ignore
except Exception:  # pragma: no cover - psutil is a hard dependency at runtime
    psutil = None  # type: ignore


# ---------------------------------------------------------------------------
# App identity (single source of truth for branding)
# ---------------------------------------------------------------------------
APP_NAME = "bettersys"
APP_VER = "v4.0 (Python edition)"
DEVELOPER = "mobitmaster"
GITHUB = "https://github.com/MobitSolidity"

IS_WINDOWS = platform.system() == "Windows"
IS_LINUX = platform.system() == "Linux"
IS_MAC = platform.system() == "Darwin"

# Severity levels (ordered worst -> best for sorting)
SEV_CRITICAL = "CRITICAL"
SEV_WARN = "WARN"
SEV_INFO = "INFO"
SEV_OK = "OK"

_SEV_ORDER = {SEV_CRITICAL: 0, SEV_WARN: 1, SEV_INFO: 2, SEV_OK: 3}


@dataclass
class Finding:
    category: str
    severity: str
    message: str
    recommendation: str = ""

    def to_dict(self) -> dict:
        return asdict(self)


@dataclass
class Fix:
    """A safe, user-selectable fix."""
    key: str
    title: str
    description: str
    warning: str = ""          # shown when the fix is NOT instantly reversible
    needs_admin: bool = False
    windows_only: bool = False
    # runner(log) -> str result message; raises on failure
    runner: Optional[Callable[[Callable[[str], None]], str]] = field(
        default=None, repr=False
    )


def human_bytes(n: float) -> str:
    """Human-readable bytes."""
    if n is None:
        return "n/a"
    units = ["B", "KB", "MB", "GB", "TB", "PB"]
    i = 0
    n = float(n)
    while n >= 1024 and i < len(units) - 1:
        n /= 1024.0
        i += 1
    return f"{n:.1f} {units[i]}"


def human_duration(seconds: float) -> str:
    seconds = int(seconds)
    days, rem = divmod(seconds, 86400)
    hours, rem = divmod(rem, 3600)
    mins, _ = divmod(rem, 60)
    parts = []
    if days:
        parts.append(f"{days}d")
    if hours:
        parts.append(f"{hours}h")
    parts.append(f"{mins}m")
    return " ".join(parts)


def _run(cmd: List[str], timeout: int = 60) -> subprocess.CompletedProcess:
    """Run a command quietly, capturing output. Offline-only commands."""
    creationflags = 0
    if IS_WINDOWS:
        creationflags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
    return subprocess.run(
        cmd,
        capture_output=True,
        text=True,
        timeout=timeout,
        creationflags=creationflags,
    )


def is_admin() -> bool:
    """Return True if running with elevated/root privileges."""
    try:
        if IS_WINDOWS:
            import ctypes  # local import: only needed on Windows

            return bool(ctypes.windll.shell32.IsUserAnAdmin())
        return os.geteuid() == 0  # type: ignore[attr-defined]
    except Exception:
        return False


class Engine:
    """The diagnostic + safe-fix engine."""

    def __init__(self, log_callback: Optional[Callable[[str, str], None]] = None,
                 skip_benchmark: bool = False):
        self.findings: List[Finding] = []
        self.skip_benchmark = skip_benchmark
        self.start_time = _dt.datetime.now()
        self.health_score = 100
        self._cancel = False
        self._external_log = log_callback
        self.log_dir = self._resolve_log_dir()
        os.makedirs(self.log_dir, exist_ok=True)
        stamp = self.start_time.strftime("%Y-%m-%d_%H%M%S")
        self.log_file = os.path.join(self.log_dir, f"{APP_NAME}_{stamp}.log")
        self.system_info: Dict[str, str] = {}
        self.log(f"{APP_NAME} {APP_VER} started on {platform.platform()}")

    # -- infrastructure ----------------------------------------------------
    def _resolve_log_dir(self) -> str:
        if IS_WINDOWS:
            base = os.environ.get("ProgramData", r"C:\ProgramData")
            return os.path.join(base, APP_NAME)
        # Linux/macOS: keep logs in the user's home so no root needed
        return os.path.join(os.path.expanduser("~"), f".{APP_NAME}")

    def log(self, message: str, level: str = "INFO") -> None:
        line = f"{_dt.datetime.now():%Y-%m-%d %H:%M:%S} [{level}] {message}"
        try:
            with open(self.log_file, "a", encoding="utf-8") as fh:
                fh.write(line + "\n")
        except Exception:
            pass
        if self._external_log:
            try:
                self._external_log(message, level)
            except Exception:
                pass

    def cancel(self) -> None:
        self._cancel = True

    @property
    def cancelled(self) -> bool:
        return self._cancel

    def add(self, category: str, severity: str, message: str,
            recommendation: str = "") -> None:
        self.findings.append(Finding(category, severity, message, recommendation))
        self.log(f"[{severity}] {category}: {message}", severity)

    # -- the full scan -----------------------------------------------------
    def run_scan(self, progress: Optional[Callable[[int, str], None]] = None) -> None:
        """Run all diagnostic checks. `progress(pct, label)` is optional."""
        self.findings.clear()
        self._cancel = False
        checks: List[tuple] = [
            ("System overview", self.check_system),
            ("CPU load", self.check_cpu),
            ("Memory", self.check_memory),
            ("Disk space", self.check_disk_space),
            ("Disk speed", self.check_disk_benchmark),
            ("Top processes", self.check_top_processes),
            ("Startup programs", self.check_startup),
            ("Network", self.check_network),
            ("Battery", self.check_battery),
            ("Temperature", self.check_temperature),
            ("Power plan", self.check_power_plan),
            ("Pending reboot / updates", self.check_updates),
            ("Security (Defender/AV)", self.check_security),
        ]
        total = len(checks)
        for i, (label, fn) in enumerate(checks):
            if self._cancel:
                self.log("Scan cancelled by user.", "WARN")
                break
            if progress:
                progress(int(i / total * 100), f"Checking: {label}")
            try:
                fn()
            except Exception as exc:  # never let one check crash the scan
                self.add(label, SEV_INFO,
                         f"Could not complete this check ({exc}).",
                         "This is usually harmless; some data needs admin rights.")
                self.log(f"Check '{label}' raised: {exc}", "ERROR")
        if progress:
            progress(100, "Scan complete")
        self.health_score = self._compute_health()
        self.log(f"Scan complete. Health score: {self.health_score}/100")

    # -- individual checks -------------------------------------------------
    def check_system(self) -> None:
        uname = platform.uname()
        boot = psutil.boot_time() if psutil else time.time()
        uptime = time.time() - boot
        ram_total = psutil.virtual_memory().total if psutil else 0
        self.system_info = {
            "OS": f"{uname.system} {uname.release}",
            "Version": platform.version(),
            "Machine": uname.machine,
            "Hostname": uname.node,
            "Processor": uname.processor or platform.processor() or "Unknown",
            "Logical CPUs": str(psutil.cpu_count(logical=True) if psutil else "?"),
            "Physical cores": str(psutil.cpu_count(logical=False) if psutil else "?"),
            "Total RAM": human_bytes(ram_total),
            "Uptime": human_duration(uptime),
            "Python": platform.python_version(),
        }
        self.add("System", SEV_INFO,
                 f"{uname.system} {uname.release} on {uname.machine}, "
                 f"{human_bytes(ram_total)} RAM, uptime {human_duration(uptime)}.")

        # Long uptime can leak memory / accumulate cruft.
        if uptime > 7 * 86400:
            self.add("System", SEV_WARN,
                     f"System has been up for {human_duration(uptime)}.",
                     "A restart every few days clears memory leaks and applies "
                     "pending updates.")
        # Low total RAM is a hardware bottleneck.
        if ram_total and ram_total < 4 * 1024 ** 3:
            self.add("System", SEV_WARN,
                     f"Only {human_bytes(ram_total)} of RAM installed.",
                     "4 GB is tight for modern Windows. 8 GB+ is recommended "
                     "(this is a hardware upgrade, not a software fix).")

    def check_cpu(self) -> None:
        if not psutil:
            return
        # Average of 3 short samples to avoid a single noisy reading.
        samples = []
        for _ in range(3):
            if self._cancel:
                return
            samples.append(psutil.cpu_percent(interval=0.4))
        load = sum(samples) / len(samples)
        if load >= 90:
            self.add("CPU", SEV_CRITICAL, f"CPU is pinned at {load:.0f}%.",
                     "Find the hungry app under 'Top processes' and close it.")
        elif load >= 70:
            self.add("CPU", SEV_WARN, f"CPU load is high ({load:.0f}%).",
                     "Something is working the CPU hard; check Top processes.")
        else:
            self.add("CPU", SEV_OK, f"CPU load is healthy ({load:.0f}%).")

    def check_memory(self) -> None:
        if not psutil:
            return
        vm = psutil.virtual_memory()
        if vm.percent >= 90:
            self.add("Memory", SEV_CRITICAL,
                     f"RAM almost full ({vm.percent:.0f}% used, "
                     f"{human_bytes(vm.available)} free).",
                     "High RAM use forces slow disk paging. Close apps or add RAM.")
        elif vm.percent >= 80:
            self.add("Memory", SEV_WARN,
                     f"RAM is under pressure ({vm.percent:.0f}% used).",
                     "Close unused apps/browser tabs to free memory.")
        else:
            self.add("Memory", SEV_OK,
                     f"RAM usage is healthy ({vm.percent:.0f}% used, "
                     f"{human_bytes(vm.available)} free).")

        try:
            swap = psutil.swap_memory()
            if swap.total and swap.percent >= 60:
                self.add("Memory", SEV_WARN,
                         f"Heavy page-file/swap use ({swap.percent:.0f}%).",
                         "Frequent swapping means RAM is the real bottleneck.")
        except Exception:
            pass

    def check_disk_space(self) -> None:
        if not psutil:
            return
        seen = set()
        for part in psutil.disk_partitions(all=False):
            if self._cancel:
                return
            # Skip pseudo / removable mounts that error out.
            if "cdrom" in part.opts or part.fstype == "":
                continue
            if part.mountpoint in seen:
                continue
            seen.add(part.mountpoint)
            try:
                usage = psutil.disk_usage(part.mountpoint)
            except Exception:
                continue
            free_pct = 100 - usage.percent
            where = part.mountpoint
            if free_pct < 10:
                self.add("Disk space", SEV_CRITICAL,
                         f"{where} is critically full "
                         f"({human_bytes(usage.free)} / {free_pct:.0f}% free).",
                         "Below 10% free badly degrades performance. Free up space "
                         "or run the 'Clean temp files' fix.")
            elif free_pct < 15:
                self.add("Disk space", SEV_WARN,
                         f"{where} is getting full "
                         f"({human_bytes(usage.free)} / {free_pct:.0f}% free).",
                         "Aim to keep 15%+ free for healthy performance.")
            else:
                self.add("Disk space", SEV_OK,
                         f"{where} has plenty of space "
                         f"({human_bytes(usage.free)} / {free_pct:.0f}% free).")

    def check_disk_benchmark(self) -> None:
        if self.skip_benchmark:
            self.add("Disk speed", SEV_INFO, "Disk benchmark skipped by request.")
            return
        # Honest-ish benchmark: write then read a temp file and time it.
        # (A perfectly uncached benchmark needs OS-specific flags; this is a
        #  pragmatic, safe approximation that still flags very slow drives.)
        size_mb = 64
        data = os.urandom(1024 * 1024)  # 1 MB block, reused
        path = os.path.join(tempfile.gettempdir(), f"{APP_NAME}_bench.tmp")
        try:
            t0 = time.perf_counter()
            with open(path, "wb") as fh:
                for _ in range(size_mb):
                    fh.write(data)
                fh.flush()
                os.fsync(fh.fileno())
            write_s = max(time.perf_counter() - t0, 1e-6)

            t0 = time.perf_counter()
            with open(path, "rb") as fh:
                while fh.read(1024 * 1024):
                    pass
            read_s = max(time.perf_counter() - t0, 1e-6)

            write_mbps = size_mb / write_s
            read_mbps = size_mb / read_s
            msg = (f"Write ~{write_mbps:.0f} MB/s, read ~{read_mbps:.0f} MB/s "
                   f"(on the drive holding the temp folder).")
            slow = min(write_mbps, read_mbps)
            if slow < 50:
                self.add("Disk speed", SEV_WARN, msg,
                         "These speeds suggest a slow/aging HDD or a failing drive. "
                         "Upgrading to an SSD is the single biggest real speedup.")
            else:
                self.add("Disk speed", SEV_OK, msg)
        finally:
            try:
                os.remove(path)
            except Exception:
                pass

    def check_top_processes(self) -> None:
        if not psutil:
            return
        procs = []
        for p in psutil.process_iter(["name", "memory_info"]):
            if self._cancel:
                return
            try:
                p.cpu_percent(None)  # prime
                procs.append(p)
            except Exception:
                continue
        time.sleep(0.5)
        rows = []
        for p in procs:
            try:
                cpu = p.cpu_percent(None)
                mem = p.info["memory_info"].rss if p.info.get("memory_info") else 0
                rows.append((p.info.get("name") or "?", cpu, mem))
            except Exception:
                continue
        top_cpu = sorted(rows, key=lambda r: r[1], reverse=True)[:5]
        top_mem = sorted(rows, key=lambda r: r[2], reverse=True)[:5]
        cpu_txt = ", ".join(f"{n} ({c:.0f}%)" for n, c, _ in top_cpu if c > 0)
        mem_txt = ", ".join(f"{n} ({human_bytes(m)})" for n, _, m in top_mem)
        if cpu_txt:
            self.add("Top processes", SEV_INFO, f"Top CPU users: {cpu_txt}.")
        if mem_txt:
            self.add("Top processes", SEV_INFO, f"Top RAM users: {mem_txt}.")

    def check_startup(self) -> None:
        items: List[str] = []
        if IS_WINDOWS:
            items = self._windows_startup_items()
        elif IS_LINUX:
            autostart = os.path.expanduser("~/.config/autostart")
            if os.path.isdir(autostart):
                items = [f for f in os.listdir(autostart) if f.endswith(".desktop")]
        count = len(items)
        if count == 0:
            self.add("Startup", SEV_OK, "No notable startup programs detected.")
        elif count <= 8:
            self.add("Startup", SEV_INFO,
                     f"{count} startup program(s) found.",
                     "This is a normal amount. " + (", ".join(items[:10])))
        else:
            self.add("Startup", SEV_WARN,
                     f"{count} startup programs found - that's boot bloat.",
                     "Each one slows boot and uses RAM. Disable ones you don't need "
                     "(Task Manager > Startup). Items: " + ", ".join(items[:15]))

    def _windows_startup_items(self) -> List[str]:
        names: List[str] = []
        try:
            import winreg  # type: ignore

            keys = [
                (winreg.HKEY_CURRENT_USER,
                 r"Software\Microsoft\Windows\CurrentVersion\Run"),
                (winreg.HKEY_LOCAL_MACHINE,
                 r"Software\Microsoft\Windows\CurrentVersion\Run"),
                (winreg.HKEY_LOCAL_MACHINE,
                 r"Software\Wow6432Node\Microsoft\Windows\CurrentVersion\Run"),
            ]
            for root, sub in keys:
                try:
                    with winreg.OpenKey(root, sub) as k:
                        i = 0
                        while True:
                            try:
                                name, _, _ = winreg.EnumValue(k, i)
                                names.append(name)
                                i += 1
                            except OSError:
                                break
                except FileNotFoundError:
                    continue
        except Exception:
            pass
        # Startup folders
        for folder in [
            os.path.join(os.environ.get("APPDATA", ""),
                         r"Microsoft\Windows\Start Menu\Programs\Startup"),
            os.path.join(os.environ.get("ProgramData", ""),
                         r"Microsoft\Windows\Start Menu\Programs\Startup"),
        ]:
            if folder and os.path.isdir(folder):
                for f in os.listdir(folder):
                    if not f.lower().endswith(".ini"):
                        names.append(os.path.splitext(f)[0])
        return names

    def check_network(self) -> None:
        if not psutil:
            return
        up = []
        for name, addrs in psutil.net_if_addrs().items():
            stats = psutil.net_if_stats().get(name)
            if stats and stats.isup and name.lower() not in ("lo", "loopback"):
                speed = f"{stats.speed} Mbps" if stats.speed else "unknown speed"
                up.append(f"{name} ({speed})")
        if up:
            self.add("Network", SEV_OK,
                     f"Active adapter(s): {', '.join(up)}.")
        else:
            self.add("Network", SEV_WARN, "No active network adapter found.",
                     "Check your Wi-Fi/Ethernet connection.")
        # Offline latency: resolve loopback only (no internet calls).
        try:
            t0 = time.perf_counter()
            socket.gethostbyname("localhost")
            _ = (time.perf_counter() - t0) * 1000
        except Exception:
            pass

    def check_battery(self) -> None:
        if not psutil or not hasattr(psutil, "sensors_battery"):
            return
        try:
            bat = psutil.sensors_battery()
        except Exception:
            bat = None
        if bat is None:
            self.add("Battery", SEV_INFO, "No battery detected (desktop or VM).")
            return
        plugged = "plugged in" if bat.power_plugged else "on battery"
        if bat.percent < 20 and not bat.power_plugged:
            self.add("Battery", SEV_WARN,
                     f"Battery low ({bat.percent:.0f}%, {plugged}).",
                     "Plug in to avoid a sudden shutdown.")
        else:
            self.add("Battery", SEV_OK,
                     f"Battery at {bat.percent:.0f}% ({plugged}).")

    def check_temperature(self) -> None:
        if not psutil or not hasattr(psutil, "sensors_temperatures"):
            self.add("Temperature", SEV_INFO,
                     "Temperature sensors not available on this platform.")
            return
        try:
            temps = psutil.sensors_temperatures()
        except Exception:
            temps = {}
        hottest = 0.0
        for entries in temps.values():
            for e in entries:
                if e.current and e.current > hottest:
                    hottest = e.current
        if hottest == 0:
            self.add("Temperature", SEV_INFO,
                     "No temperature readings available (needs sensor support).")
        elif hottest >= 85:
            self.add("Temperature", SEV_CRITICAL,
                     f"Running hot ({hottest:.0f} C).",
                     "Overheating causes thermal throttling. Clean fans/vents, "
                     "improve airflow.")
        elif hottest >= 75:
            self.add("Temperature", SEV_WARN, f"Temperature elevated ({hottest:.0f} C).",
                     "Keep an eye on cooling/airflow.")
        else:
            self.add("Temperature", SEV_OK, f"Temperature is fine ({hottest:.0f} C).")

    def check_power_plan(self) -> None:
        if not IS_WINDOWS:
            self.add("Power plan", SEV_INFO,
                     "Power-plan check applies to Windows only.")
            return
        try:
            res = _run(["powercfg", "/getactivescheme"], timeout=15)
            out = res.stdout.strip()
            if "Power saver" in out or "Économie" in out:
                self.add("Power plan", SEV_WARN,
                         "Active plan is 'Power saver' - it throttles the CPU.",
                         "Switch to 'Balanced' for normal speed "
                         "(the 'Disable Power Saver' fix does this).")
            else:
                self.add("Power plan", SEV_OK, f"Active power plan: {out}")
        except Exception:
            self.add("Power plan", SEV_INFO, "Could not read the active power plan.")

    def check_updates(self) -> None:
        if not IS_WINDOWS:
            self.add("Updates", SEV_INFO,
                     "Windows Update check applies to Windows only.")
            return
        # Pending-reboot heuristic via well-known registry keys (offline).
        pending = False
        try:
            import winreg  # type: ignore

            probes = [
                (winreg.HKEY_LOCAL_MACHINE,
                 r"SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired"),
                (winreg.HKEY_LOCAL_MACHINE,
                 r"SYSTEM\CurrentControlSet\Control\Session Manager\PendingFileRenameOperations"),
            ]
            for root, sub in probes:
                try:
                    with winreg.OpenKey(root, sub):
                        pending = True
                        break
                except FileNotFoundError:
                    continue
        except Exception:
            pass
        if pending:
            self.add("Updates", SEV_WARN, "A reboot is pending to finish updates.",
                     "Restart when convenient to apply pending updates/fixes.")
        else:
            self.add("Updates", SEV_OK, "No pending reboot detected.")

    def check_security(self) -> None:
        if not IS_WINDOWS:
            self.add("Security", SEV_INFO,
                     "Antivirus/Defender check applies to Windows only.")
            return
        try:
            ps = (
                "Get-MpComputerStatus | "
                "Select-Object -Property AntivirusEnabled,RealTimeProtectionEnabled,"
                "AntivirusSignatureAge | ConvertTo-Json"
            )
            res = _run(["powershell", "-NoProfile", "-Command", ps], timeout=30)
            data = _json.loads(res.stdout) if res.stdout.strip() else {}
            av_on = data.get("AntivirusEnabled", True)
            rtp_on = data.get("RealTimeProtectionEnabled", True)
            sig_age = data.get("AntivirusSignatureAge", 0)
            if not av_on or not rtp_on:
                self.add("Security", SEV_WARN,
                         "Antivirus / real-time protection appears disabled.",
                         "Re-enable Windows Defender or your AV.")
            elif sig_age and sig_age > 7:
                self.add("Security", SEV_WARN,
                         f"AV signatures are {sig_age} days old.",
                         "Update your antivirus definitions.")
            else:
                self.add("Security", SEV_OK,
                         "Antivirus and real-time protection are active.")
        except Exception:
            self.add("Security", SEV_INFO,
                     "Could not query Defender status (needs admin or AV present).")

    # -- health score ------------------------------------------------------
    def _compute_health(self) -> int:
        """Category-capped, severity-weighted score (0-100)."""
        weights = {  # how much a bad category can subtract
            "Disk space": 25,
            "Disk speed": 20,
            "Memory": 20,
            "CPU": 18,
            "Temperature": 18,
            "System": 12,
            "Security": 12,
            "Updates": 8,
            "Startup": 8,
            "Network": 6,
            "Battery": 4,
            "Power plan": 6,
            "Top processes": 0,
        }
        # worst severity per category
        worst: Dict[str, str] = {}
        for f in self.findings:
            cur = worst.get(f.category)
            if cur is None or _SEV_ORDER[f.severity] < _SEV_ORDER[cur]:
                worst[f.category] = f.severity
        score = 100
        for cat, sev in worst.items():
            w = weights.get(cat, 6)
            if sev == SEV_CRITICAL:
                score -= w
            elif sev == SEV_WARN:
                score -= int(w * 0.5)
        return max(0, min(100, score))

    # -- counts for the GUI ------------------------------------------------
    def severity_counts(self) -> Dict[str, int]:
        counts = {SEV_CRITICAL: 0, SEV_WARN: 0, SEV_INFO: 0, SEV_OK: 0}
        for f in self.findings:
            counts[f.severity] = counts.get(f.severity, 0) + 1
        return counts

    # =====================================================================
    # SAFE FIXES
    # =====================================================================
    def available_fixes(self) -> List[Fix]:
        """Return the catalogue of safe fixes for the current platform."""
        fixes = [
            Fix("clean_temp", "Clean temporary files",
                "Delete files in your temp folder(s) and empty the Recycle Bin. "
                "Windows recreates anything it still needs.",
                runner=self._fix_clean_temp),
            Fix("flush_dns", "Flush DNS cache",
                "Clear cached DNS lookups. Fully reversible (rebuilds itself).",
                needs_admin=False, windows_only=True, runner=self._fix_flush_dns),
            Fix("disable_power_saver", "Disable Power Saver (set Balanced)",
                "Switch the power plan from 'Power saver' to 'Balanced' so the CPU "
                "is no longer throttled.",
                windows_only=True, runner=self._fix_power_balanced),
            Fix("rebuild_thumbnails", "Rebuild icon & thumbnail cache",
                "Delete the thumbnail cache so Explorer rebuilds clean thumbnails.",
                windows_only=True, runner=self._fix_thumbnail_cache),
            Fix("optimize_drives", "Optimize drives (TRIM/defrag)",
                "Run Windows drive optimization: TRIM for SSDs, defrag for HDDs.",
                needs_admin=True, windows_only=True, runner=self._fix_optimize_drives),
        ]
        # On non-Windows, keep only the universally-safe ones.
        if not IS_WINDOWS:
            fixes = [f for f in fixes if not f.windows_only]
        return fixes

    # -- fix implementations ----------------------------------------------
    def _fix_clean_temp(self, log: Callable[[str], None]) -> str:
        dirs = []
        if IS_WINDOWS:
            for env in ("TEMP", "TMP"):
                p = os.environ.get(env)
                if p:
                    dirs.append(p)
            win = os.environ.get("WINDIR", r"C:\Windows")
            dirs.append(os.path.join(win, "Temp"))
        else:
            dirs.append(tempfile.gettempdir())
        dirs = list(dict.fromkeys(dirs))  # dedupe, preserve order

        removed = 0
        freed = 0
        for d in dirs:
            if not os.path.isdir(d):
                continue
            log(f"Cleaning {d} ...")
            for name in os.listdir(d):
                path = os.path.join(d, name)
                try:
                    if os.path.isfile(path) or os.path.islink(path):
                        freed += os.path.getsize(path)
                        os.remove(path)
                        removed += 1
                    elif os.path.isdir(path):
                        sz = self._dir_size(path)
                        shutil.rmtree(path, ignore_errors=True)
                        freed += sz
                        removed += 1
                except (PermissionError, OSError):
                    continue  # file in use - skip safely

        # Empty Recycle Bin on Windows (best-effort, no error if unavailable)
        if IS_WINDOWS:
            try:
                import ctypes
                # SHEmptyRecycleBin: flags = no confirm | no progress | no sound
                ctypes.windll.shell32.SHEmptyRecycleBinW(None, None, 0x07)
                log("Emptied the Recycle Bin.")
            except Exception:
                pass
        return f"Removed {removed} item(s), freed ~{human_bytes(freed)}."

    @staticmethod
    def _dir_size(path: str) -> int:
        total = 0
        for root, _, files in os.walk(path):
            for f in files:
                try:
                    total += os.path.getsize(os.path.join(root, f))
                except OSError:
                    pass
        return total

    def _fix_flush_dns(self, log: Callable[[str], None]) -> str:
        if IS_WINDOWS:
            _run(["ipconfig", "/flushdns"], timeout=20)
            return "DNS resolver cache flushed."
        return "DNS flush is Windows-only; nothing to do."

    def _fix_power_balanced(self, log: Callable[[str], None]) -> str:
        if not IS_WINDOWS:
            return "Power plan changes are Windows-only."
        # Balanced GUID is fixed across Windows installs.
        balanced = "381b4222-f694-41f0-9685-ff5bb260df2e"
        _run(["powercfg", "/setactive", balanced], timeout=15)
        return "Power plan set to 'Balanced'."

    def _fix_thumbnail_cache(self, log: Callable[[str], None]) -> str:
        if not IS_WINDOWS:
            return "Thumbnail cache is Windows-only."
        local = os.environ.get("LOCALAPPDATA", "")
        cache = os.path.join(local, r"Microsoft\Windows\Explorer")
        removed = 0
        if os.path.isdir(cache):
            for f in os.listdir(cache):
                if f.lower().startswith(("thumbcache_", "iconcache_")):
                    try:
                        os.remove(os.path.join(cache, f))
                        removed += 1
                    except OSError:
                        pass
        return f"Removed {removed} cache file(s). Explorer will rebuild them."

    def _fix_optimize_drives(self, log: Callable[[str], None]) -> str:
        if not IS_WINDOWS:
            return "Drive optimization is Windows-only."
        res = _run(["defrag", "C:", "/O"], timeout=600)
        return "Drive optimization requested for C: (TRIM/defrag as appropriate)."

    # =====================================================================
    # REPORTS
    # =====================================================================
    def export_json(self, path: str) -> str:
        payload = {
            "app": APP_NAME,
            "version": APP_VER,
            "generated": _dt.datetime.now().isoformat(timespec="seconds"),
            "platform": platform.platform(),
            "health_score": self.health_score,
            "system_info": self.system_info,
            "severity_counts": self.severity_counts(),
            "findings": [f.to_dict() for f in self.findings],
        }
        with open(path, "w", encoding="utf-8") as fh:
            _json.dump(payload, fh, indent=2, ensure_ascii=False)
        self.log(f"JSON report written: {path}")
        return path

    def export_html(self, path: str) -> str:
        e = _html.escape
        counts = self.severity_counts()
        sev_color = {
            SEV_CRITICAL: "#e74c3c", SEV_WARN: "#f39c12",
            SEV_INFO: "#3498db", SEV_OK: "#2ecc71",
        }
        score = self.health_score
        score_color = "#2ecc71" if score >= 80 else "#f39c12" if score >= 50 else "#e74c3c"

        rows = []
        # worst first
        for f in sorted(self.findings, key=lambda x: _SEV_ORDER[x.severity]):
            rec = f"<div class='rec'>{e(f.recommendation)}</div>" if f.recommendation else ""
            rows.append(
                f"<tr><td><span class='badge' style='background:{sev_color[f.severity]}'>"
                f"{e(f.severity)}</span></td><td>{e(f.category)}</td>"
                f"<td>{e(f.message)}{rec}</td></tr>"
            )
        sysinfo = "".join(
            f"<tr><th>{e(k)}</th><td>{e(v)}</td></tr>"
            for k, v in self.system_info.items()
        )
        html_doc = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{APP_NAME} report</title>
<style>
 body{{font-family:Segoe UI,Arial,sans-serif;background:#0f1419;color:#e6e6e6;margin:0;padding:24px}}
 .wrap{{max-width:960px;margin:0 auto}}
 h1{{margin:0 0 4px}} .sub{{color:#8aa;margin-bottom:20px}}
 .score{{font-size:64px;font-weight:700;color:{score_color}}}
 .card{{background:#1a2230;border-radius:12px;padding:20px;margin-bottom:20px}}
 .counts span{{display:inline-block;margin-right:14px;font-weight:600}}
 table{{width:100%;border-collapse:collapse}}
 th,td{{text-align:left;padding:8px 10px;border-bottom:1px solid #2a3445;vertical-align:top}}
 .badge{{color:#fff;padding:2px 10px;border-radius:10px;font-size:12px;font-weight:700}}
 .rec{{color:#9fb0c0;font-size:13px;margin-top:4px}}
 .info th{{width:160px;color:#8aa}}
 footer{{color:#677;font-size:12px;margin-top:30px;text-align:center}}
</style></head><body><div class="wrap">
 <h1>{APP_NAME} {APP_VER}</h1>
 <div class="sub">Diagnostic report &middot; {e(_dt.datetime.now().strftime('%Y-%m-%d %H:%M:%S'))} &middot; {e(platform.platform())}</div>
 <div class="card" style="text-align:center">
   <div>Health Score</div><div class="score">{score}<span style="font-size:24px;color:#677">/100</span></div>
   <div class="counts">
     <span style="color:{sev_color[SEV_CRITICAL]}">Critical: {counts[SEV_CRITICAL]}</span>
     <span style="color:{sev_color[SEV_WARN]}">Warnings: {counts[SEV_WARN]}</span>
     <span style="color:{sev_color[SEV_INFO]}">Info: {counts[SEV_INFO]}</span>
     <span style="color:{sev_color[SEV_OK]}">OK: {counts[SEV_OK]}</span>
   </div>
 </div>
 <div class="card"><h2>System</h2><table class="info">{sysinfo}</table></div>
 <div class="card"><h2>Findings</h2><table>
   <tr><th>Severity</th><th>Category</th><th>Details</th></tr>
   {''.join(rows)}
 </table></div>
 <footer>{APP_NAME} {APP_VER} &middot; by {DEVELOPER} &middot; {GITHUB}<br>
 Honest note: real speedups come from removing genuine bottlenecks. This tool only applies safe, documented fixes.</footer>
</div></body></html>"""
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(html_doc)
        self.log(f"HTML report written: {path}")
        return path


if __name__ == "__main__":
    # Simple CLI for headless testing / power users.
    eng = Engine(skip_benchmark="--fast" in sys.argv)

    def _p(pct, label):
        print(f"[{pct:3d}%] {label}")

    eng.run_scan(progress=_p)
    print(f"\nHealth score: {eng.health_score}/100")
    print(f"Severity counts: {eng.severity_counts()}\n")
    for f in sorted(eng.findings, key=lambda x: _SEV_ORDER[x.severity]):
        print(f"  [{f.severity:8}] {f.category}: {f.message}")
        if f.recommendation:
            print(f"             -> {f.recommendation}")
    if "--report" in sys.argv:
        out = os.path.join(eng.log_dir, "report.html")
        eng.export_html(out)
        eng.export_json(out.replace(".html", ".json"))
        print(f"\nReports written to {eng.log_dir}")
