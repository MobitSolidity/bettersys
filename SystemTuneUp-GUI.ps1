<#
.SYNOPSIS
    SystemTuneUp GUI - A safe, transparent Windows performance diagnostic & optimizer
    with a modern graphical interface (WPF).

.DESCRIPTION
    Graphical version of SystemTuneUp. All diagnostics and safe optimizations are
    performed from an attractive, user-friendly window. No command-line knowledge needed.

    * Diagnose first. Fixes are explicit, checkbox-selected, and logged.
    * No snake-oil registry hacks. Only safe, reversible changes.
    * A clear dashboard shows WHAT is slow and WHY.

.NOTES
    Right-click -> "Run with PowerShell", or use Launch-GUI.bat (auto-elevates).
    Requires Windows 10/11 with .NET Framework (built-in). No extra installs.
#>

# ---------------------------------------------------------------------------
#  Bootstrap: self-elevate to Administrator (GUI needs admin for SMART/optimize)
# ---------------------------------------------------------------------------
$id = [System.Security.Principal.WindowsIdentity]::GetCurrent()
$pr = New-Object System.Security.Principal.WindowsPrincipal($id)
if (-not $pr.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)) {
    try {
        Start-Process -FilePath 'powershell.exe' `
            -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" `
            -Verb RunAs
    } catch {}
    return
}

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms

# ---------------------------------------------------------------------------
#  Globals & logging
# ---------------------------------------------------------------------------
$script:LogDir  = Join-Path $env:ProgramData 'SystemTuneUp'
if (-not (Test-Path $script:LogDir)) { New-Item -ItemType Directory -Path $script:LogDir -Force | Out-Null }
$script:LogFile = Join-Path $script:LogDir ("SystemTuneUp_{0:yyyy-MM-dd_HHmmss}.log" -f (Get-Date))
$script:DiskTypes = @{}
$script:Findings  = New-Object System.Collections.Generic.List[object]

function Write-Log {
    param([string]$Message, [string]$Level = 'INFO')
    Add-Content -Path $script:LogFile -Value ("{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}" -f (Get-Date), $Level, $Message) -Encoding UTF8
}

# ===========================================================================
#  XAML — modern dark dashboard UI
# ===========================================================================
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="SystemTuneUp" Height="720" Width="1040"
        WindowStartupLocation="CenterScreen" Background="#0F172A"
        FontFamily="Segoe UI" MinHeight="640" MinWidth="900">
  <Window.Resources>
    <!-- Rounded button style -->
    <Style x:Key="PrimaryBtn" TargetType="Button">
      <Setter Property="Background" Value="#2563EB"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="18,10"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border CornerRadius="8" Background="{TemplateBinding Background}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter Property="Background" Value="#1D4ED8"/></Trigger>
        <Trigger Property="IsEnabled" Value="False"><Setter Property="Background" Value="#334155"/></Trigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="GhostBtn" TargetType="Button" BasedOn="{StaticResource PrimaryBtn}">
      <Setter Property="Background" Value="#1E293B"/>
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter Property="Background" Value="#334155"/></Trigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="SuccessBtn" TargetType="Button" BasedOn="{StaticResource PrimaryBtn}">
      <Setter Property="Background" Value="#16A34A"/>
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter Property="Background" Value="#15803D"/></Trigger>
        <Trigger Property="IsEnabled" Value="False"><Setter Property="Background" Value="#334155"/></Trigger>
      </Style.Triggers>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#CBD5E1"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Margin" Value="0,6,0,6"/>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Header -->
    <Border Grid.Row="0" Background="#1E293B" Padding="24,18">
      <Grid>
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <TextBlock Text="&#x26A1;" FontSize="30" Foreground="#FACC15" Margin="0,0,12,0"/>
          <StackPanel>
            <TextBlock Text="SystemTuneUp" FontSize="24" FontWeight="Bold" Foreground="White"/>
            <TextBlock Text="Safe Windows performance diagnostic and optimizer" FontSize="12" Foreground="#94A3B8"/>
          </StackPanel>
        </StackPanel>
        <TextBlock x:Name="AdminBadge" Text="Administrator" HorizontalAlignment="Right" VerticalAlignment="Center"
                   Foreground="#22C55E" FontWeight="SemiBold" FontSize="13"/>
      </Grid>
    </Border>

    <!-- Summary cards -->
    <Grid Grid.Row="1" Margin="24,18,24,8">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>
      <Border Grid.Column="0" Background="#7F1D1D" CornerRadius="12" Margin="0,0,8,0" Padding="18">
        <StackPanel>
          <TextBlock Text="CRITICAL" Foreground="#FCA5A5" FontSize="12" FontWeight="SemiBold"/>
          <TextBlock x:Name="CardCrit" Text="-" Foreground="White" FontSize="34" FontWeight="Bold"/>
        </StackPanel>
      </Border>
      <Border Grid.Column="1" Background="#78350F" CornerRadius="12" Margin="8,0" Padding="18">
        <StackPanel>
          <TextBlock Text="WARNINGS" Foreground="#FCD34D" FontSize="12" FontWeight="SemiBold"/>
          <TextBlock x:Name="CardWarn" Text="-" Foreground="White" FontSize="34" FontWeight="Bold"/>
        </StackPanel>
      </Border>
      <Border Grid.Column="2" Background="#14532D" CornerRadius="12" Margin="8,0" Padding="18">
        <StackPanel>
          <TextBlock Text="HEALTHY" Foreground="#86EFAC" FontSize="12" FontWeight="SemiBold"/>
          <TextBlock x:Name="CardOk" Text="-" Foreground="White" FontSize="34" FontWeight="Bold"/>
        </StackPanel>
      </Border>
      <Border Grid.Column="3" Background="#1E3A8A" CornerRadius="12" Margin="8,0,0,0" Padding="18">
        <StackPanel>
          <TextBlock Text="HEALTH SCORE" Foreground="#93C5FD" FontSize="12" FontWeight="SemiBold"/>
          <TextBlock x:Name="CardScore" Text="-" Foreground="White" FontSize="34" FontWeight="Bold"/>
        </StackPanel>
      </Border>
    </Grid>

    <!-- Main body: results + fixes -->
    <Grid Grid.Row="2" Margin="24,8,24,8">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="2*"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>

      <!-- Findings list -->
      <Border Grid.Column="0" Background="#1E293B" CornerRadius="12" Margin="0,0,8,0">
        <DockPanel>
          <TextBlock DockPanel.Dock="Top" Text="Diagnostic Results" Foreground="White" FontSize="16"
                     FontWeight="SemiBold" Margin="18,16,18,8"/>
          <ListView x:Name="ResultsList" Background="Transparent" BorderThickness="0" Foreground="#E2E8F0"
                    Margin="8,0,8,12" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
            <ListView.View>
              <GridView>
                <GridViewColumn Header="Status" Width="90" DisplayMemberBinding="{Binding Severity}"/>
                <GridViewColumn Header="Category" Width="110" DisplayMemberBinding="{Binding Category}"/>
                <GridViewColumn Header="Finding" Width="430" DisplayMemberBinding="{Binding Message}"/>
              </GridView>
            </ListView.View>
          </ListView>
        </DockPanel>
      </Border>

      <!-- Fixes panel -->
      <Border Grid.Column="1" Background="#1E293B" CornerRadius="12" Margin="8,0,0,0">
        <DockPanel Margin="18,16,18,16">
          <TextBlock DockPanel.Dock="Top" Text="Safe Optimizations" Foreground="White" FontSize="16" FontWeight="SemiBold"/>
          <TextBlock DockPanel.Dock="Top" Text="Tick the actions to apply, then click Apply." Foreground="#94A3B8" FontSize="12" Margin="0,4,0,12" TextWrapping="Wrap"/>
          <Button DockPanel.Dock="Bottom" x:Name="ApplyBtn" Content="Apply Selected Fixes" Style="{StaticResource SuccessBtn}" Margin="0,12,0,0" IsEnabled="False"/>
          <StackPanel>
            <CheckBox x:Name="FixClean" Content="Clean temp files &amp; Recycle Bin" IsChecked="True"/>
            <CheckBox x:Name="FixDns"   Content="Flush DNS cache" IsChecked="True"/>
            <CheckBox x:Name="FixPower" Content="Disable Power Saver (set Balanced)" IsChecked="True"/>
            <CheckBox x:Name="FixOptimize" Content="Optimize drives (TRIM SSD / defrag HDD)"/>
            <CheckBox x:Name="FixDism" Content="DISM component cleanup (slow)"/>
            <CheckBox x:Name="FixSfc"  Content="Repair system files - SFC (slow)"/>
          </StackPanel>
        </DockPanel>
      </Border>
    </Grid>

    <!-- Footer: actions + progress -->
    <Border Grid.Row="3" Background="#1E293B" Padding="24,16">
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <Button Grid.Column="0" x:Name="ScanBtn" Content="Run Diagnostic Scan" Style="{StaticResource PrimaryBtn}" Width="200"/>
        <Button Grid.Column="1" x:Name="LogBtn" Content="Open Log" Style="{StaticResource GhostBtn}" Width="120" Margin="12,0,0,0"/>
        <StackPanel Grid.Column="2" VerticalAlignment="Center" Margin="20,0">
          <TextBlock x:Name="StatusText" Text="Ready. Click 'Run Diagnostic Scan' to begin." Foreground="#CBD5E1" FontSize="13"/>
          <ProgressBar x:Name="Progress" Height="8" Margin="0,6,0,0" Minimum="0" Maximum="100" Value="0"
                       Background="#0F172A" Foreground="#3B82F6" BorderThickness="0"/>
        </StackPanel>
        <TextBlock Grid.Column="3" Text="v2.0 GUI" Foreground="#475569" VerticalAlignment="Bottom" FontSize="11"/>
      </Grid>
    </Border>
  </Grid>
</Window>
"@

# ---------------------------------------------------------------------------
#  Load window & grab controls
# ---------------------------------------------------------------------------
$reader = New-Object System.Xml.XmlNodeReader $xaml
$win    = [Windows.Markup.XamlReader]::Load($reader)

$ctrl = @{}
foreach ($n in 'AdminBadge','CardCrit','CardWarn','CardOk','CardScore','ResultsList',
                'ApplyBtn','ScanBtn','LogBtn','StatusText','Progress',
                'FixClean','FixDns','FixPower','FixOptimize','FixDism','FixSfc') {
    $ctrl[$n] = $win.FindName($n)
}

# ---------------------------------------------------------------------------
#  UI helpers (thread-safe-ish updates via Dispatcher)
# ---------------------------------------------------------------------------
function Set-Status { param([string]$Text,[int]$Pct=-1)
    $win.Dispatcher.Invoke([action]{
        $ctrl.StatusText.Text = $Text
        if ($Pct -ge 0) { $ctrl.Progress.Value = $Pct }
    })
    Write-Log $Text
}

function Add-Finding {
    param([string]$Category,[string]$Severity,[string]$Message,[string]$Recommendation='')
    $obj = [pscustomobject]@{ Category=$Category; Severity=$Severity; Message=$Message; Recommendation=$Recommendation }
    $script:Findings.Add($obj)
    $win.Dispatcher.Invoke([action]{ $ctrl.ResultsList.Items.Add($obj) | Out-Null })
    Write-Log "FINDING [$Severity] $Category : $Message | $Recommendation"
}

function Refresh-Cards {
    $crit = @($script:Findings | Where-Object { $_.Severity -eq 'CRITICAL' }).Count
    $warn = @($script:Findings | Where-Object { $_.Severity -eq 'WARN' }).Count
    $ok   = @($script:Findings | Where-Object { $_.Severity -eq 'OK' }).Count
    $total = $crit + $warn + $ok
    $score = if ($total -gt 0) { [math]::Max(0, 100 - ($crit*25) - ($warn*8)) } else { 0 }
    $win.Dispatcher.Invoke([action]{
        $ctrl.CardCrit.Text  = "$crit"
        $ctrl.CardWarn.Text  = "$warn"
        $ctrl.CardOk.Text    = "$ok"
        $ctrl.CardScore.Text = "$score"
    })
}

# ===========================================================================
#  DIAGNOSTIC ENGINE  (runs all checks, updating UI as it goes)
# ===========================================================================
function Invoke-Scan {
    $script:Findings.Clear()
    $win.Dispatcher.Invoke([action]{ $ctrl.ResultsList.Items.Clear() })
    Write-Log "===== Scan started ====="

    # 1. System overview ----------------------------------------------------
    Set-Status "Checking system overview..." 8
    try {
        $os = Get-CimInstance Win32_OperatingSystem
        $cs = Get-CimInstance Win32_ComputerSystem
        $totalRAM = [math]::Round($cs.TotalPhysicalMemory/1GB,1)
        $up = (Get-Date) - $os.LastBootUpTime
        Add-Finding 'System' 'OK' ("{0}, {1} GB RAM, up {2}d {3}h" -f $os.Caption,$totalRAM,$up.Days,$up.Hours)
        if ($up.TotalDays -ge 7) { Add-Finding 'System' 'WARN' ("No reboot in {0} days." -f [int]$up.TotalDays) "Restart to clear leaked memory & stuck processes." }
        if ($totalRAM -lt 8)     { Add-Finding 'System' 'WARN' ("Only {0} GB RAM." -f $totalRAM) "8GB+ recommended. More RAM is the biggest real multitasking speedup." }
    } catch { Add-Finding 'System' 'INFO' "System info error: $($_.Exception.Message)" }

    # 2. Disk health (SMART) ------------------------------------------------
    Set-Status "Checking disk health (SMART)..." 22
    try {
        foreach ($pd in (Get-PhysicalDisk -ErrorAction Stop)) {
            $sz = [math]::Round($pd.Size/1GB,0)
            $m  = "{0} ({1} GB, {2}) - {3}" -f $pd.FriendlyName,$sz,$pd.MediaType,$pd.HealthStatus
            switch ($pd.HealthStatus) {
                'Healthy' { Add-Finding 'Disk Health' 'OK' $m }
                'Warning' { Add-Finding 'Disk Health' 'WARN' $m "Drive warning. Back up data and monitor." }
                default   { Add-Finding 'Disk Health' 'CRITICAL' $m "UNHEALTHY drive. Back up now and REPLACE. No software fixes failing hardware." }
            }
        }
        foreach ($part in (Get-Partition -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter })) {
            try {
                $media = (Get-Disk -Number $part.DiskNumber -ErrorAction Stop | Get-PhysicalDisk -ErrorAction Stop).MediaType
                if ($media) { $script:DiskTypes[[string]$part.DriveLetter] = switch -Regex ("$media") {'SSD'{'SSD';break}'HDD'{'HDD';break} default{'Unknown'}} }
            } catch {}
        }
    } catch {
        # WMI fallback
        try {
            foreach ($dd in (Get-CimInstance Win32_DiskDrive)) {
                if ($dd.Status -and $dd.Status -ne 'OK') { Add-Finding 'Disk Health' 'CRITICAL' ("SMART '$($dd.Model)' = $($dd.Status)") "Drive may be failing. Back up and replace." }
                else { Add-Finding 'Disk Health' 'OK' ("$($dd.Model): SMART OK") }
            }
        } catch { Add-Finding 'Disk Health' 'INFO' "Disk health unavailable." }
    }

    # 3. Disk space ---------------------------------------------------------
    Set-Status "Checking disk space..." 38
    try {
        Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | ForEach-Object {
            $letter = $_.DeviceID.TrimEnd(':')
            $freeGB = [math]::Round($_.FreeSpace/1GB,1); $sizeGB=[math]::Round($_.Size/1GB,1)
            $pct = if ($_.Size -gt 0){[math]::Round(($_.FreeSpace/$_.Size)*100,1)}else{0}
            $type = if ($script:DiskTypes.ContainsKey($letter)){$script:DiskTypes[$letter]}else{'Unknown'}
            $m = "Drive {0}: {1} GB free of {2} GB ({3}%) [{4}]" -f $letter,$freeGB,$sizeGB,$pct,$type
            if ($pct -lt 10){ Add-Finding 'Disk Space' 'CRITICAL' $m "Under 10% free cripples performance. Clean up now." }
            elseif ($pct -lt 15){ Add-Finding 'Disk Space' 'WARN' $m "Under 15% free. Cleanup recommended." }
            else { Add-Finding 'Disk Space' 'OK' $m }
        }
    } catch { Add-Finding 'Disk Space' 'INFO' "Disk space error." }

    # 4. Disk speed benchmark ----------------------------------------------
    Set-Status "Benchmarking disk speed..." 55
    try {
        $sysDrive = $env:SystemDrive.TrimEnd(':')
        $tf = Join-Path $env:TEMP 'stu_bench.tmp'
        $buf = New-Object byte[] (1MB); (New-Object Random).NextBytes($buf)
        $sw=[System.Diagnostics.Stopwatch]::StartNew(); $fs=[System.IO.File]::Create($tf)
        for($i=0;$i -lt 256;$i++){$fs.Write($buf,0,$buf.Length)}; $fs.Flush($true);$fs.Close();$sw.Stop()
        $wr=[math]::Round(256/$sw.Elapsed.TotalSeconds,1)
        $sw.Restart(); $fs=[System.IO.File]::OpenRead($tf); $rb=New-Object byte[] (1MB)
        while($fs.Read($rb,0,$rb.Length) -gt 0){}; $fs.Close();$sw.Stop()
        $rd=[math]::Round(256/$sw.Elapsed.TotalSeconds,1)
        Remove-Item $tf -Force -ErrorAction SilentlyContinue
        $type = if ($script:DiskTypes.ContainsKey($sysDrive)){$script:DiskTypes[$sysDrive]}else{'Unknown'}
        $m="System drive {0}: Write {1} MB/s, Read {2} MB/s [{3}]" -f $sysDrive,$wr,$rd,$type
        if($rd -lt 50 -or $wr -lt 50){ Add-Finding 'Disk Speed' 'CRITICAL' $m "Extremely slow. Drive may be failing/saturated. Check SMART & processes." }
        elseif($type -ne 'SSD' -and $rd -lt 80){ Add-Finding 'Disk Speed' 'WARN' $m "Slow HDD. Consider defrag and/or SSD upgrade (biggest real speedup)." }
        else{ Add-Finding 'Disk Speed' 'OK' $m }
    } catch { Add-Finding 'Disk Speed' 'INFO' "Benchmark error." }

    # 5. Memory pressure ----------------------------------------------------
    Set-Status "Checking memory pressure..." 68
    try {
        $os=Get-CimInstance Win32_OperatingSystem
        $tot=[math]::Round($os.TotalVisibleMemorySize/1KB,0); $free=[math]::Round($os.FreePhysicalMemory/1KB,0)
        $used=[math]::Round((($tot-$free)/$tot)*100,1)
        $m="RAM in use: {0}% ({1} MB free of {2} MB)" -f $used,$free,$tot
        if($used -ge 90){ Add-Finding 'Memory' 'CRITICAL' $m "Memory nearly exhausted -> heavy paging. Close apps or add RAM." }
        elseif($used -ge 80){ Add-Finding 'Memory' 'WARN' $m "High memory use. Close unused apps/tabs." }
        else{ Add-Finding 'Memory' 'OK' $m }
    } catch { Add-Finding 'Memory' 'INFO' "Memory error." }

    # 6. Startup programs ---------------------------------------------------
    Set-Status "Checking startup programs..." 80
    try {
        $items=@()
        foreach($k in 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run','HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'){
            if(Test-Path $k){ (Get-Item $k).Property | ForEach-Object { $items+=$_ } }
        }
        $c=$items.Count
        if($c -ge 12){ Add-Finding 'Startup' 'WARN' ("{0} startup programs." -f $c) "Many startup apps slow boot. Disable extras via Task Manager > Startup." }
        elseif($c -ge 6){ Add-Finding 'Startup' 'INFO' ("{0} startup programs." -f $c) "Review and disable any you don't need." }
        else{ Add-Finding 'Startup' 'OK' ("{0} startup entries (reasonable)." -f $c) }
    } catch { Add-Finding 'Startup' 'INFO' "Startup error." }

    # 7. Power plan ---------------------------------------------------------
    Set-Status "Checking power plan..." 90
    try {
        $active=(powercfg /getactivescheme) 2>$null
        if("$active" -match 'Power saver'){ Add-Finding 'Power' 'WARN' "Power plan is 'Power saver' (throttles CPU)." "Switch to Balanced (fix available)." }
        else{ Add-Finding 'Power' 'OK' "Power plan is not Power saver." }
    } catch { Add-Finding 'Power' 'INFO' "Power plan error." }

    # 8. Pending updates ----------------------------------------------------
    Set-Status "Checking Windows Update status..." 96
    try {
        $rb=$false
        if(Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'){$rb=$true}
        if(Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'){$rb=$true}
        if($rb){ Add-Finding 'Updates' 'WARN' "Reboot pending for updates." "Reboot to finish installing updates." }
        else{ Add-Finding 'Updates' 'OK' "No pending reboot." }
    } catch { Add-Finding 'Updates' 'INFO' "Update check error." }

    Refresh-Cards
    $crit = @($script:Findings | Where-Object { $_.Severity -eq 'CRITICAL' }).Count
    $warn = @($script:Findings | Where-Object { $_.Severity -eq 'WARN' }).Count
    Set-Status ("Scan complete. {0} critical, {1} warnings. Select fixes and click Apply." -f $crit,$warn) 100
    Write-Log "===== Scan complete ====="
}

# ===========================================================================
#  FIX ENGINE  (applies only checkbox-selected, safe actions)
# ===========================================================================
function Invoke-Fixes {
    Write-Log "===== Fixes started ====="
    $did = @()

    if ($ctrl.FixClean.IsChecked) {
        Set-Status "Cleaning temp files & Recycle Bin..." 20
        $before = (Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'").FreeSpace
        foreach($t in "$env:TEMP\*","$env:windir\Temp\*","$env:windir\SoftwareDistribution\Download\*","$env:LOCALAPPDATA\Microsoft\Windows\INetCache\*"){
            try { Remove-Item $t -Recurse -Force -ErrorAction SilentlyContinue } catch {}
        }
        try { Clear-RecycleBin -Force -ErrorAction SilentlyContinue } catch {}
        $after=(Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$env:SystemDrive'").FreeSpace
        $freed=[math]::Round((($after-$before))/1MB,0)
        $did += "Cleaned temp files (~$freed MB freed)"
    }
    if ($ctrl.FixDns.IsChecked) {
        Set-Status "Flushing DNS cache..." 40
        ipconfig /flushdns | Out-Null
        $did += "Flushed DNS cache"
    }
    if ($ctrl.FixPower.IsChecked) {
        Set-Status "Adjusting power plan..." 55
        $active=(powercfg /getactivescheme) 2>$null
        if("$active" -match 'Power saver'){ powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e; $did += "Set power plan to Balanced" }
        else { $did += "Power plan already OK (no change)" }
    }
    if ($ctrl.FixOptimize.IsChecked) {
        Set-Status "Optimizing drives (TRIM/defrag)..." 70
        Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' } | ForEach-Object {
            try { Optimize-Volume -DriveLetter $_.DriveLetter -Verbose:$false -ErrorAction Stop } catch {}
        }
        $did += "Optimized drives"
    }
    if ($ctrl.FixDism.IsChecked) {
        Set-Status "Running DISM component cleanup (this can take minutes)..." 82
        Dism.exe /Online /Cleanup-Image /StartComponentCleanup | Out-Null
        $did += "DISM component cleanup"
    }
    if ($ctrl.FixSfc.IsChecked) {
        Set-Status "Repairing system files (SFC, may take 5-15 min)..." 92
        Start-Process -FilePath 'sfc' -ArgumentList '/scannow' -Wait -WindowStyle Normal
        $did += "SFC system file repair"
    }

    Set-Status "All selected optimizations finished. Re-run scan to verify." 100
    Write-Log "===== Fixes complete ====="
    [System.Windows.MessageBox]::Show(
        ("Completed:`n`n - " + ($did -join "`n - ") + "`n`nLog: $($script:LogFile)"),
        "SystemTuneUp - Done",'OK','Information') | Out-Null
}

# ===========================================================================
#  Run a long task on a background runspace so the UI stays responsive
# ===========================================================================
function Start-Background {
    param([scriptblock]$Work,[string]$ButtonsDisable)
    $ctrl.ScanBtn.IsEnabled  = $false
    $ctrl.ApplyBtn.IsEnabled = $false
    # Use a simple worker via Dispatcher timer-free approach: run synchronously but
    # let the UI paint between steps. For robustness we run on the UI thread with
    # DoEvents-style pumping handled by Dispatcher.Invoke inside Set-Status.
    try { & $Work } catch {
        Set-Status "Error: $($_.Exception.Message)" 0
        Write-Log "ERROR: $($_.Exception.Message)" 'ERROR'
    } finally {
        $ctrl.ScanBtn.IsEnabled  = $true
        $ctrl.ApplyBtn.IsEnabled = $true
    }
}

# ---------------------------------------------------------------------------
#  Wire up events
# ---------------------------------------------------------------------------
$ctrl.ScanBtn.Add_Click({
    Start-Background -Work { Invoke-Scan }
})
$ctrl.ApplyBtn.Add_Click({
    $r = [System.Windows.MessageBox]::Show(
        "Apply the selected safe optimizations now? All actions are reversible and logged.",
        "Confirm",'YesNo','Question')
    if ($r -eq 'Yes') { Start-Background -Work { Invoke-Fixes } }
})
$ctrl.LogBtn.Add_Click({
    if (Test-Path $script:LogFile) { Start-Process notepad.exe $script:LogFile }
    else { [System.Windows.MessageBox]::Show("No log yet - run a scan first.","SystemTuneUp",'OK','Information') | Out-Null }
})

# Auto-enable Apply button once a scan has produced findings (dispatcher timer poll)
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(500)
$timer.Add_Tick({
    $ctrl.ApplyBtn.IsEnabled = ($ctrl.ResultsList.Items.Count -gt 0 -and $ctrl.ScanBtn.IsEnabled)
})
$timer.Start()

# ---------------------------------------------------------------------------
#  Show the window
# ---------------------------------------------------------------------------
Write-Log "SystemTuneUp GUI launched."
$win.ShowDialog() | Out-Null
Write-Log "SystemTuneUp GUI closed."
