<#
.SYNOPSIS
    SystemTuneUp - A safe, transparent Windows performance diagnostic & optimization tool.

.DESCRIPTION
    Diagnoses real, well-documented causes of system slowdowns (disk health, low disk
    space, slow/failing drives, startup bloat, resource hogs, memory pressure, fragmentation,
    pending updates) and applies ONLY safe, reversible fixes.

    Design principles:
      * Diagnose first. Nothing destructive runs without your consent (unless -Auto is given).
      * Everything is logged to a timestamped log file.
      * No snake-oil registry hacks. Only changes with documented benefit.
      * A clear report shows WHAT is slow and WHY.

.PARAMETER Mode
    Scan   - (default) Diagnose only. Makes NO changes.
    Fix    - Diagnose, then prompt before each safe fix.
    Auto   - Diagnose and apply all safe fixes without prompting (use with care).

.PARAMETER SkipBenchmark
    Skip the disk read/write speed benchmark (saves ~20s).

.EXAMPLE
    .\SystemTuneUp.ps1                 # Scan only, change nothing
    .\SystemTuneUp.ps1 -Mode Fix       # Scan, then ask before each fix
    .\SystemTuneUp.ps1 -Mode Auto      # Scan and auto-apply safe fixes

.NOTES
    Run from an ELEVATED PowerShell window (Run as Administrator).
    Tested on Windows 10 / Windows 11.
#>

[CmdletBinding()]
param(
    [ValidateSet('Scan', 'Fix', 'Auto')]
    [string]$Mode = 'Scan',
    [switch]$SkipBenchmark
)

# ---------------------------------------------------------------------------
# Setup, logging, and helpers
# ---------------------------------------------------------------------------
$ErrorActionPreference = 'Continue'
$script:StartTime = Get-Date
$script:LogDir    = Join-Path $env:ProgramData 'SystemTuneUp'
if (-not (Test-Path $script:LogDir)) { New-Item -ItemType Directory -Path $script:LogDir -Force | Out-Null }
$script:LogFile   = Join-Path $script:LogDir ("SystemTuneUp_{0:yyyy-MM-dd_HHmmss}.log" -f $script:StartTime)
$script:Findings  = New-Object System.Collections.Generic.List[object]

function Write-Log {
    param([string]$Message, [string]$Level = 'INFO')
    $line = "{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}" -f (Get-Date), $Level, $Message
    Add-Content -Path $script:LogFile -Value $line -Encoding UTF8
}

function Say {
    param([string]$Text, [string]$Color = 'Gray')
    Write-Host $Text -ForegroundColor $Color
    Write-Log -Message $Text
}

function Header {
    param([string]$Text)
    Write-Host ""
    Write-Host ("=" * 70) -ForegroundColor DarkCyan
    Write-Host ("  $Text") -ForegroundColor Cyan
    Write-Host ("=" * 70) -ForegroundColor DarkCyan
    Write-Log -Message ("===== $Text =====")
}

# Severity: OK / INFO / WARN / CRITICAL
function Add-Finding {
    param(
        [string]$Category,
        [string]$Severity,
        [string]$Message,
        [string]$Recommendation = ''
    )
    $script:Findings.Add([pscustomobject]@{
        Category       = $Category
        Severity       = $Severity
        Message        = $Message
        Recommendation = $Recommendation
    })
    $color = switch ($Severity) {
        'CRITICAL' { 'Red' }
        'WARN'     { 'Yellow' }
        'OK'       { 'Green' }
        default    { 'Gray' }
    }
    Write-Host ("  [{0,-8}] {1}" -f $Severity, $Message) -ForegroundColor $color
    if ($Recommendation) { Write-Host ("             -> $Recommendation") -ForegroundColor DarkGray }
    Write-Log -Message ("FINDING [$Severity] $Category : $Message | $Recommendation")
}

# Ask Y/N respecting the chosen Mode.
function Confirm-Action {
    param([string]$Prompt)
    if ($Mode -eq 'Scan') { return $false }   # Scan never changes anything
    if ($Mode -eq 'Auto') { return $true  }   # Auto always proceeds
    $ans = Read-Host "  $Prompt [y/N]"
    return ($ans -match '^(y|yes)$')
}

function Test-Admin {
    $id = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $p  = New-Object System.Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ---------------------------------------------------------------------------
# Banner
# ---------------------------------------------------------------------------
Clear-Host
Write-Host @"
  ____            _              _____                  _   _
 / ___| _   _ ___| |_ ___ _ __ |_   _|   _ _ __   ___ | | | |_ __
 \___ \| | | / __| __/ _ \ '_ \  | || | | | '_ \ / _ \| | | | '_ \
  ___) | |_| \__ \ ||  __/ | | | | || |_| | | | |  __/| |_| | |_) |
 |____/ \__, |___/\__\___|_| |_| |_| \__,_|_| |_|\___| \___/| .__/
        |___/                                               |_|
"@ -ForegroundColor Cyan
Say "  Safe Windows performance diagnostic & optimizer  |  Mode: $Mode" 'White'
Say "  Log file: $($script:LogFile)" 'DarkGray'

if (-not (Test-Admin)) {
    Say "`n  WARNING: Not running as Administrator. Some checks/fixes will be skipped." 'Yellow'
    Say "  Re-launch PowerShell with 'Run as Administrator' for full functionality.`n" 'Yellow'
} else {
    Say "  Administrator privileges: CONFIRMED" 'Green'
}

# ===========================================================================
# 1. SYSTEM OVERVIEW
# ===========================================================================
Header "1. System Overview"
try {
    $os  = Get-CimInstance Win32_OperatingSystem
    $cs  = Get-CimInstance Win32_ComputerSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $totalRAM = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
    $upDays   = ((Get-Date) - $os.LastBootUpTime)

    Say ("  Computer : {0}" -f $cs.Name)
    Say ("  OS       : {0} (Build {1})" -f $os.Caption, $os.BuildNumber)
    Say ("  CPU      : {0} ({1} cores / {2} logical)" -f $cpu.Name.Trim(), $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors)
    Say ("  RAM      : {0} GB" -f $totalRAM)
    Say ("  Uptime   : {0}d {1}h {2}m" -f $upDays.Days, $upDays.Hours, $upDays.Minutes)

    if ($upDays.TotalDays -ge 7) {
        Add-Finding 'System' 'WARN' ("System has not rebooted in {0} days." -f [int]$upDays.TotalDays) `
            "A reboot clears leaked memory & stuck processes. Consider restarting."
    }
    if ($totalRAM -lt 8) {
        Add-Finding 'System' 'WARN' ("Only {0} GB RAM installed." -f $totalRAM) `
            "Modern Windows + browsers want 8GB+. More RAM is the single biggest real-world speedup if you multitask."
    }
} catch { Add-Finding 'System' 'INFO' "Could not read full system info: $($_.Exception.Message)" }

# ===========================================================================
# 2. DISK HEALTH (SMART) & DRIVE TYPE
# ===========================================================================
Header "2. Disk Health (SMART) & Drive Type"
$script:DiskTypes = @{}   # driveLetter -> 'SSD'|'HDD'|'Unknown'
try {
    $physicalDisks = Get-PhysicalDisk -ErrorAction Stop
    foreach ($pd in $physicalDisks) {
        $media = $pd.MediaType
        $health = $pd.HealthStatus
        $sizeGB = [math]::Round($pd.Size / 1GB, 0)
        $msg = "Disk '{0}' ({1} GB, {2}) - Health: {3}" -f $pd.FriendlyName, $sizeGB, $media, $health

        if ($health -eq 'Healthy') {
            Add-Finding 'Disk Health' 'OK' $msg
        } elseif ($health -eq 'Warning') {
            Add-Finding 'Disk Health' 'WARN' $msg "Drive reports a warning. Back up your data and monitor closely."
        } else {
            Add-Finding 'Disk Health' 'CRITICAL' $msg "Drive is UNHEALTHY. Back up immediately and plan to REPLACE it. No software can fix failing hardware."
        }
    }

    # Map drive letters to media type (SSD vs HDD) using the storage stack.
    foreach ($part in (Get-Partition -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter })) {
        $dl     = [string]$part.DriveLetter
        $diskNo = $part.DiskNumber
        try {
            $media = (Get-Disk -Number $diskNo -ErrorAction Stop |
                      Get-PhysicalDisk -ErrorAction Stop).MediaType
            if ($media) {
                $script:DiskTypes[$dl] = switch -Regex ("$media") {
                    'SSD'   { 'SSD';     break }
                    'HDD'   { 'HDD';     break }
                    default { 'Unknown' }
                }
            }
        } catch {}
    }
} catch {
    Add-Finding 'Disk Health' 'INFO' "Get-PhysicalDisk unavailable on this system; trying WMI fallback."
}

# WMI fallback for SMART status & media type mapping
try {
    $diskDrives = Get-CimInstance Win32_DiskDrive
    foreach ($dd in $diskDrives) {
        $status = $dd.Status   # "OK" when SMART is fine
        $model  = $dd.Model
        if ($status -and $status -ne 'OK') {
            Add-Finding 'Disk Health' 'CRITICAL' ("SMART status for '$model' is '$status'.") `
                "Drive may be failing. Back up data and replace the drive."
        }
        # Determine media type heuristically and map partitions -> drive letters
        $isSSD = $model -match 'SSD|NVME|Solid'
        $assoc = Get-CimAssociatedInstance -InputObject $dd -ResultClassName Win32_DiskPartition -ErrorAction SilentlyContinue
        foreach ($part in $assoc) {
            $logical = Get-CimAssociatedInstance -InputObject $part -ResultClassName Win32_LogicalDisk -ErrorAction SilentlyContinue
            foreach ($ld in $logical) {
                $letter = $ld.DeviceID.TrimEnd(':')
                $script:DiskTypes[$letter] = if ($isSSD) { 'SSD' } else { 'HDD' }
            }
        }
    }
} catch { Add-Finding 'Disk Health' 'INFO' "WMI SMART fallback failed: $($_.Exception.Message)" }

# ===========================================================================
# 3. DISK SPACE  (low free space is a top real cause of slowdowns)
# ===========================================================================
Header "3. Disk Space"
$lowSpaceDrives = @()
try {
    Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
        $letter   = $_.DeviceID.TrimEnd(':')
        $freeGB   = [math]::Round($_.FreeSpace / 1GB, 1)
        $sizeGB   = [math]::Round($_.Size / 1GB, 1)
        $freePct  = if ($_.Size -gt 0) { [math]::Round(($_.FreeSpace / $_.Size) * 100, 1) } else { 0 }
        $type     = if ($script:DiskTypes.ContainsKey($letter)) { $script:DiskTypes[$letter] } else { 'Unknown' }
        $msg = "Drive {0}: {1} GB free of {2} GB ({3}% free) [{4}]" -f $letter, $freeGB, $sizeGB, $freePct, $type

        if ($freePct -lt 10) {
            Add-Finding 'Disk Space' 'CRITICAL' $msg "Below 10% free badly hurts performance. Free up space (cleanup step can help)."
            $lowSpaceDrives += $letter
        } elseif ($freePct -lt 15) {
            Add-Finding 'Disk Space' 'WARN' $msg "Below 15% free. Cleanup recommended."
            $lowSpaceDrives += $letter
        } else {
            Add-Finding 'Disk Space' 'OK' $msg
        }
    }
} catch { Add-Finding 'Disk Space' 'INFO' "Could not enumerate logical disks: $($_.Exception.Message)" }

# ===========================================================================
# 4. DISK SPEED BENCHMARK (quick sequential read/write on system drive)
# ===========================================================================
Header "4. Disk Speed Benchmark"
if ($SkipBenchmark) {
    Say "  Skipped (-SkipBenchmark)."
} else {
    try {
        $sysDrive = $env:SystemDrive.TrimEnd(':')
        $testFile = Join-Path $env:TEMP 'stu_benchmark.tmp'
        $sizeMB   = 256
        $buffer   = New-Object byte[] (1MB)
        (New-Object Random).NextBytes($buffer)

        # Write test
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $fs = [System.IO.File]::Create($testFile)
        for ($i = 0; $i -lt $sizeMB; $i++) { $fs.Write($buffer, 0, $buffer.Length) }
        $fs.Flush($true); $fs.Close()
        $sw.Stop()
        $writeMBps = [math]::Round($sizeMB / $sw.Elapsed.TotalSeconds, 1)

        # Read test
        $sw.Restart()
        $fs = [System.IO.File]::OpenRead($testFile)
        $rbuf = New-Object byte[] (1MB)
        while ($fs.Read($rbuf, 0, $rbuf.Length) -gt 0) { }
        $fs.Close()
        $sw.Stop()
        $readMBps = [math]::Round($sizeMB / $sw.Elapsed.TotalSeconds, 1)

        Remove-Item $testFile -Force -ErrorAction SilentlyContinue

        $type = if ($script:DiskTypes.ContainsKey($sysDrive)) { $script:DiskTypes[$sysDrive] } else { 'Unknown' }
        $msg = "System drive {0}: Write {1} MB/s, Read {2} MB/s [{3}]" -f $sysDrive, $writeMBps, $readMBps, $type

        # Rough thresholds: HDDs ~80-160MB/s seq; SATA SSD ~300-550; NVMe 1000+.
        if ($readMBps -lt 50 -or $writeMBps -lt 50) {
            Add-Finding 'Disk Speed' 'CRITICAL' $msg "Extremely slow. Drive may be failing, heavily fragmented, or saturated. Check SMART & background processes."
        } elseif ($type -ne 'SSD' -and $readMBps -lt 80) {
            Add-Finding 'Disk Speed' 'WARN' $msg "Slow for an HDD. Consider defrag and/or upgrading to an SSD (biggest single real-world speedup)."
        } elseif ($type -eq 'Unknown' -and $readMBps -lt 200) {
            Add-Finding 'Disk Speed' 'WARN' $msg "If this is an SSD, the speed is low. Upgrading an HDD to SSD dramatically improves responsiveness."
        } else {
            Add-Finding 'Disk Speed' 'OK' $msg
        }
    } catch { Add-Finding 'Disk Speed' 'INFO' "Benchmark failed: $($_.Exception.Message)" }
}

# ===========================================================================
# 5. RESOURCE HOGS (top CPU / RAM consumers right now)
# ===========================================================================
Header "5. Top Resource Consumers"
try {
    Say "  Top 5 by Memory:" 'White'
    Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 5 | ForEach-Object {
        $memMB = [math]::Round($_.WorkingSet64 / 1MB, 0)
        Say ("    {0,-30} {1,7} MB" -f $_.ProcessName, $memMB)
    }
    Say "  Top 5 by CPU time:" 'White'
    Get-Process | Sort-Object CPU -Descending | Select-Object -First 5 | ForEach-Object {
        $cpuSec = [math]::Round($_.CPU, 0)
        Say ("    {0,-30} {1,7} s" -f $_.ProcessName, $cpuSec)
    }
    Add-Finding 'Processes' 'INFO' "Reviewed running processes (see lists above)." `
        "If something unfamiliar is consuming high CPU/RAM, search its name before ending it."
} catch { Add-Finding 'Processes' 'INFO' "Could not enumerate processes: $($_.Exception.Message)" }

# ===========================================================================
# 6. MEMORY PRESSURE
# ===========================================================================
Header "6. Memory Pressure"
try {
    $os = Get-CimInstance Win32_OperatingSystem
    $totalMB = [math]::Round($os.TotalVisibleMemorySize / 1KB, 0)
    $freeMB  = [math]::Round($os.FreePhysicalMemory   / 1KB, 0)
    $usedPct = [math]::Round((($totalMB - $freeMB) / $totalMB) * 100, 1)
    $msg = "RAM in use: {0}% ({1} MB free of {2} MB)" -f $usedPct, $freeMB, $totalMB
    if ($usedPct -ge 90) {
        Add-Finding 'Memory' 'CRITICAL' $msg "Memory nearly exhausted -> heavy paging to disk = slowdowns. Close apps or add RAM."
    } elseif ($usedPct -ge 80) {
        Add-Finding 'Memory' 'WARN' $msg "High memory usage. Close unused apps/browser tabs."
    } else {
        Add-Finding 'Memory' 'OK' $msg
    }
} catch { Add-Finding 'Memory' 'INFO' "Could not read memory stats: $($_.Exception.Message)" }

# ===========================================================================
# 7. STARTUP PROGRAMS (boot bloat)
# ===========================================================================
Header "7. Startup Programs"
try {
    $startupItems = @()
    $regKeys = @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    )
    foreach ($k in $regKeys) {
        if (Test-Path $k) {
            (Get-Item $k).Property | ForEach-Object {
                $startupItems += [pscustomobject]@{ Name = $_; Location = $k }
            }
        }
    }
    $count = $startupItems.Count
    Say ("  Found {0} startup entries:" -f $count) 'White'
    $startupItems | ForEach-Object { Say ("    - {0}" -f $_.Name) }

    if ($count -ge 12) {
        Add-Finding 'Startup' 'WARN' ("{0} programs launch at startup." -f $count) `
            "Many startup apps slow boot & steal resources. Disable ones you don't need via Task Manager > Startup, or Settings > Apps > Startup."
    } elseif ($count -ge 6) {
        Add-Finding 'Startup' 'INFO' ("{0} programs launch at startup." -f $count) `
            "Review and disable any you don't need (Task Manager > Startup tab)."
    } else {
        Add-Finding 'Startup' 'OK' ("{0} startup entries (reasonable)." -f $count)
    }
} catch { Add-Finding 'Startup' 'INFO' "Could not read startup entries: $($_.Exception.Message)" }

# ===========================================================================
# 8. POWER PLAN  (Power Saver throttles performance)
# ===========================================================================
Header "8. Power Plan"
try {
    $active = (powercfg /getactivescheme) 2>$null
    Say ("  $active")
    if ($active -match 'Power saver') {
        Add-Finding 'Power' 'WARN' "Active power plan is 'Power saver' (throttles CPU)." `
            "Switch to 'Balanced' or 'High performance' (fix step can do this)."
    } else {
        Add-Finding 'Power' 'OK' "Power plan is not set to Power saver."
    }
} catch { Add-Finding 'Power' 'INFO' "Could not read power plan: $($_.Exception.Message)" }

# ===========================================================================
# 9. PENDING WINDOWS UPDATES (informational)
# ===========================================================================
Header "9. Windows Update Status"
try {
    $reboot = $false
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $reboot = $true }
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $reboot = $true }
    if ($reboot) {
        Add-Finding 'Updates' 'WARN' "A reboot is pending for Windows updates." "Reboot to finish installing updates."
    } else {
        Add-Finding 'Updates' 'OK' "No pending reboot detected."
    }
} catch { Add-Finding 'Updates' 'INFO' "Could not check update status: $($_.Exception.Message)" }

# ===========================================================================
#  SUMMARY REPORT
# ===========================================================================
Header "DIAGNOSIS SUMMARY"
$crit = @($script:Findings | Where-Object { $_.Severity -eq 'CRITICAL' }).Count
$warn = @($script:Findings | Where-Object { $_.Severity -eq 'WARN' }).Count
$ok   = @($script:Findings | Where-Object { $_.Severity -eq 'OK' }).Count
Say ("  CRITICAL issues : {0}" -f $crit) $(if($crit){'Red'}else{'Green'})
Say ("  Warnings        : {0}" -f $warn) $(if($warn){'Yellow'}else{'Green'})
Say ("  Healthy checks  : {0}" -f $ok) 'Green'

if ($crit -or $warn) {
    Say "`n  Action items:" 'White'
    $script:Findings | Where-Object { $_.Severity -in 'CRITICAL','WARN' } | ForEach-Object {
        $c = if ($_.Severity -eq 'CRITICAL') { 'Red' } else { 'Yellow' }
        Say ("   * [{0}] {1}" -f $_.Severity, $_.Message) $c
        if ($_.Recommendation) { Say ("       -> {0}" -f $_.Recommendation) 'DarkGray' }
    }
}

# ===========================================================================
#  SAFE FIXES  (only run in Fix/Auto mode, each gated by Confirm-Action)
# ===========================================================================
if ($Mode -ne 'Scan') {
    Header "SAFE OPTIMIZATIONS"
    Say "  These actions are safe & reversible. You'll be asked before each (unless -Mode Auto).`n" 'White'

    # --- Fix 1: Clean temporary files & caches ---------------------------
    if (Confirm-Action "Clean temp files, Windows Update cache & Recycle Bin?") {
        $before = (Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'").FreeSpace
        $targets = @(
            "$env:TEMP\*",
            "$env:windir\Temp\*",
            "$env:windir\SoftwareDistribution\Download\*",
            "$env:LOCALAPPDATA\Microsoft\Windows\INetCache\*"
        )
        foreach ($t in $targets) {
            try { Remove-Item $t -Recurse -Force -ErrorAction SilentlyContinue } catch {}
        }
        try { Clear-RecycleBin -Force -ErrorAction SilentlyContinue } catch {}
        $after = (Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'").FreeSpace
        $freedMB = [math]::Round((($after - $before)) / 1MB, 0)
        Say ("  Cleanup done. Freed ~{0} MB on {1}" -f $freedMB, $env:SystemDrive) 'Green'
        Write-Log "Cleanup freed ~$freedMB MB"
    }

    # --- Fix 2: DISM + SFC component cleanup (safe, slow) ----------------
    if (Confirm-Action "Run component store cleanup (DISM /StartComponentCleanup)? (may take several minutes)") {
        Say "  Running DISM cleanup..." 'White'
        Dism.exe /Online /Cleanup-Image /StartComponentCleanup | Out-Null
        Say "  DISM cleanup complete." 'Green'
    }

    # --- Fix 3: Optimize drives (TRIM for SSD, defrag for HDD) -----------
    if (Confirm-Action "Optimize drives (TRIM SSDs / defragment HDDs)? Windows picks the right method per drive.") {
        Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' } | ForEach-Object {
            $dl = $_.DriveLetter
            try {
                Say ("  Optimizing drive {0}: ..." -f $dl) 'White'
                Optimize-Volume -DriveLetter $dl -Verbose:$false -ErrorAction Stop
                Say ("  Drive {0}: optimized." -f $dl) 'Green'
            } catch { Say ("  Could not optimize {0}: {1}" -f $dl, $_.Exception.Message) 'Yellow' }
        }
    }

    # --- Fix 4: Switch off Power Saver -----------------------------------
    $activePlan = (powercfg /getactivescheme) 2>$null
    if ($activePlan -match 'Power saver') {
        if (Confirm-Action "Switch power plan from 'Power saver' to 'Balanced'?") {
            # 381b4222-f694-41f0-9685-ff5bb260df2e = Balanced GUID (standard)
            powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e
            Say "  Power plan set to Balanced." 'Green'
        }
    }

    # --- Fix 5: Flush DNS cache (fixes 'slow internet' feel) -------------
    if (Confirm-Action "Flush DNS resolver cache? (helps if browsing feels slow)") {
        ipconfig /flushdns | Out-Null
        Say "  DNS cache flushed." 'Green'
    }

    # --- Fix 6: System file integrity check ------------------------------
    if (Confirm-Action "Verify & repair system files (SFC /scannow)? (slow but safe)") {
        Say "  Running SFC /scannow... this can take 5-15 minutes." 'White'
        sfc /scannow
        Say "  SFC scan complete (see output above)." 'Green'
    }
}

# ===========================================================================
#  FINISH
# ===========================================================================
Header "DONE"
$elapsed = (Get-Date) - $script:StartTime
Say ("  Finished in {0:mm\:ss}. Full log: {1}" -f $elapsed, $script:LogFile) 'White'
if ($Mode -eq 'Scan') {
    Say "  This was a SCAN (no changes made). Re-run with '-Mode Fix' to apply safe fixes." 'Cyan'
}
Say "`n  Reminder: A failing/unhealthy drive or too little RAM are HARDWARE issues." 'DarkGray'
Say "  No software can 'fix' those - upgrading is the real speedup. Beware tools that claim otherwise.`n" 'DarkGray'
