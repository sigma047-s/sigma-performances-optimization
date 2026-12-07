#Requires -RunAsAdministrator

# =============================================================================
# SIGMA PERFORMANCES - ALL-IN-ONE OPTIMIZATION SUITE
# -----------------------------------------------------------------------------
# Order:
#   1. Windows Defender  -> DISABLE or RESTORE (menu choice)
#   2. Device Cleanup    (Unknown + Ghost devices)
#   3. Telemetry Removal
#   4. PowerCfg Registry
#   5. CPU Optimization  (AC / DC)
#
# Single 'Y' confirmation at start. Reboot prompt at end.
# =============================================================================

$script:TotalSteps  = 5
$script:CurrentStep = 0

# -----------------------------------------------------------------------------
# CLEAN PINNED PROGRESS BAR
# -----------------------------------------------------------------------------
$script:BarActive  = $false
$script:BarTop     = 0
$script:BarPercent = 0
$script:BarStatus  = ''
$script:BarName    = ''
$script:BarStart   = Get-Date
$script:LastDraw   = [datetime]::MinValue
$script:SpinIdx    = 0
$script:Unicode    = $true

try {
    $cp = [Console]::OutputEncoding.CodePage
    if ($cp -ne 65001 -and $cp -ne 1200) {
        try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 }
        catch { $script:Unicode = $false }
    }
} catch { $script:Unicode = $false }

if ($script:Unicode) {
    $script:Fill  = '█'
    $script:Empty = '░'
    $script:Spins = @('⠋','⠙','⠹','⠸','⠼','⠴','⠦','⠧','⠇','⠏')
} else {
    $script:Fill  = '#'
    $script:Empty = '-'
    $script:Spins = @('|','/','-','\')
}

function Format-Dur {
    param([timespan]$T)
    if ($T.TotalMinutes -ge 1) { '{0}m {1:00}s' -f [int]$T.TotalMinutes, $T.Seconds }
    else                       { '{0:0.0}s'     -f $T.TotalSeconds }
}

function Draw-Bar {
    if (-not $script:BarActive) { return }
    $now = Get-Date
    if (($now - $script:LastDraw).TotalMilliseconds -lt 90) { return }
    $script:LastDraw = $now

    $w = 80
    try { $w = [Console]::WindowWidth } catch {}
    if ($w -lt 60)  { $w = 60 }
    if ($w -gt 200) { $w = 200 }

    $pct     = [math]::Round($script:BarPercent)
    if ($pct -gt 100) { $pct = 100 }
    if ($pct -lt 0)   { $pct = 0 }
    $elapsed = (Get-Date) - $script:BarStart
    $spin    = $script:Spins[$script:SpinIdx++ % $script:Spins.Count]

    $eta = '--'
    if ($pct -gt 0) {
        $totalSec = $elapsed.TotalSeconds / ($pct / 100.0)
        $left     = $totalSec - $elapsed.TotalSeconds
        if ($left -le 1) { $eta = 'now' } else { $eta = Format-Dur ([timespan]::FromSeconds($left)) }
    }

    $suffix = (' {0,3}%   {1} / {2}' -f $pct, (Format-Dur $elapsed), $eta)
    $prefix = "  $spin ["
    $barW   = $w - $prefix.Length - $suffix.Length - 2
    if ($barW -lt 20) { $barW = 20 }
    $filled = [math]::Round($barW * $pct / 100.0)
    if ($filled -gt $barW) { $filled = $barW }
    $bar    = ($script:Fill * $filled) + ($script:Empty * ($barW - $filled))

    $line0 = '  SIGMA PERFORMANCES'
    $line1 = "$prefix$bar]$suffix"
    $line2 = ('  Step {0}/{1} · {2}' -f $script:CurrentStep, $script:TotalSteps, $script:BarName)

    $pad = {
        param($s)
        if ($s.Length -ge $w) { return $s.Substring(0, $w) }
        return $s + (' ' * ($w - $s.Length))
    }

    try {
        [Console]::SetCursorPosition(0, $script:BarTop + 0); Write-Host (& $pad $line0) -NoNewline -ForegroundColor DarkCyan
        [Console]::SetCursorPosition(0, $script:BarTop + 1); Write-Host (& $pad $line1) -NoNewline -ForegroundColor Green
        [Console]::SetCursorPosition(0, $script:BarTop + 2); Write-Host (& $pad $line2) -NoNewline -ForegroundColor Cyan
        [Console]::SetCursorPosition(0, $script:BarTop + 4)
    } catch {}
}

function Start-Bar {
    param([string]$Name)
    $script:BarActive  = $true
    $script:BarName    = $Name
    $script:BarPercent = 0
    $script:BarStart   = Get-Date
    Clear-Host
    $script:BarTop = [Console]::CursorTop
    Write-Host ''
    Write-Host ''
    Write-Host ''
    Write-Host ''
    Draw-Bar
}

function Set-Bar {
    param([double]$Percent, [string]$Name)
    if ($null -ne $Name) { $script:BarName = $Name }
    if ($Percent -gt $script:BarPercent) { $script:BarPercent = $Percent }
    Draw-Bar
}

function Stop-Bar {
    $script:BarPercent = 100
    Draw-Bar
    $script:BarActive = $false
}

# -----------------------------------------------------------------------------
# Progress helpers (kept in original shape, wired to the pinned bar)
# -----------------------------------------------------------------------------
function Write-OverallProgress {
    param([string]$Status, [int]$SubPercent = 0)
    $overall = (($script:CurrentStep - 1) + ($SubPercent / 100)) / $script:TotalSteps * 100
    if ($overall -gt 100) { $overall = 100 }
    if ($overall -lt 0)   { $overall = 0 }
    Set-Bar -Percent $overall -Name $Status
}

function Write-SubProgress {
    param([string]$Activity, [string]$Status, [int]$PercentComplete)
    if ($PercentComplete -gt 100) { $PercentComplete = 100 }
    if ($PercentComplete -lt 0)   { $PercentComplete = 0 }
    $overall = (($script:CurrentStep - 1) + ($PercentComplete / 100)) / $script:TotalSteps * 100
    Set-Bar -Percent $overall
}

function Complete-SubProgress {
    param([string]$Activity)
    # No-op - bar handled by Write-OverallProgress
}

function Reset-AllProgress {
    # No-op - we never used Write-Progress
}

# =============================================================================
# INTRO + SINGLE CONFIRMATION
# =============================================================================
Clear-Host
Write-Host ""
Write-Host "========== SIGMA PERFORMANCES ==========" -ForegroundColor Green
Write-Host ""
Write-Host "[WARNING] This will apply ALL of the following, in order:" -ForegroundColor Yellow
Write-Host "   1. Windows Defender  -> Disable OR Restore (you choose at runtime)" -ForegroundColor Yellow
Write-Host "   2. Device Cleanup    (Unknown + Ghost devices)" -ForegroundColor Yellow
Write-Host "   3. Telemetry & Tracking Removal" -ForegroundColor Yellow
Write-Host "   4. PowerCfg Registry values" -ForegroundColor Yellow
Write-Host "   5. CPU Optimization  (AC / DC)" -ForegroundColor Yellow
Write-Host ""
Write-Host "Make sure you have a System Restore point!" -ForegroundColor Red
Write-Host ""

$confirm = Read-Host "Proceed with ALL optimizations? (Y/N)"
if ($confirm -ne "Y" -and $confirm -ne "y") {
    Write-Host "Exiting. No changes made." -ForegroundColor Cyan
    exit 0
}

# =============================================================================
# STEP 1 - WINDOWS DEFENDER  (DISABLE  OR  RESTORE)
# =============================================================================
Clear-Host
Write-Host ""
Write-Host "========== STEP 1 - WINDOWS DEFENDER ==========" -ForegroundColor Green
Write-Host ""
Write-Host "Choose what to do with Windows Defender:" -ForegroundColor Yellow
Write-Host ""
Write-Host "   1) DISABLE  - write policy DWORDs = 1 and stop Defender services" -ForegroundColor White
Write-Host "   2) RESTORE  - delete only the DWORD values added by this script" -ForegroundColor White
Write-Host "   3) SKIP     - leave Windows Defender untouched" -ForegroundColor White
Write-Host ""
Write-Host "   Tip: use RESTORE only after you previously ran DISABLE." -ForegroundColor DarkGray
Write-Host ""

$defChoice = Read-Host "Enter 1, 2 or 3"

$defMode = 'SKIPPED'
if ($defChoice -eq "1") {
    Write-Host ""
    Write-Host "[WARNING] Disabling Defender removes real-time protection." -ForegroundColor Red
    $verify = Read-Host "Type 'YES' to confirm DISABLE"
    if ($verify -eq "YES") { $defMode = 'DISABLE' }
}
elseif ($defChoice -eq "2") {
    $defMode = 'RESTORE'
}

# -----------------------------------------------------------------------------
# Now start the bar. From here on, nothing prints until the run is over.
# -----------------------------------------------------------------------------
Start-Bar -Name 'Windows Defender'

# -----------------------------------------------------------------------------
# Helper: silently delete a value if it exists (logs failures)
# -----------------------------------------------------------------------------
function Remove-RegValue {
    param([string]$Path, [string]$Name)
    try {
        if (Test-Path $Path) {
            $prop = Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
            if ($null -ne $prop) {
                Remove-ItemProperty -Path $Path -Name $Name -Force -ErrorAction Stop
            }
        }
    }
    catch {
        Add-Content -Path $errorLog -Value "$Path\$Name : $($_.Exception.Message)"
    }
}

function Set-RegDword {
    param([string]$Path, [string]$Name, [int]$Value)
    try {
        if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType DWord -Force -ErrorAction Stop | Out-Null
    }
    catch {
        Add-Content -Path $errorLog -Value "$Path\$Name : $($_.Exception.Message)"
    }
}

function Disable-DefenderProtection {
    $defenderPolicy = "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender"
    $rtpPolicy      = "$defenderPolicy\Real-Time Protection"
    $sigPolicy      = "$defenderPolicy\Signature Updates"
    $spynetPolicy   = "$defenderPolicy\Spynet"
    $featuresKey    = "HKLM:\SOFTWARE\Microsoft\Windows Defender\Features"

    Write-SubProgress -Activity "Defender Disable" -Status "Creating Defender root DWORDs..." -PercentComplete 10
    $rootValues = @(
        "DisableAntiSpyware",
        "DisableRealtimeMonitoring",
        "DisableAntiVirus",
        "DisableSpecialRunningModes",
        "DisableRoutinelyTackingAction",
        "ServiceKeepAlive"
    )
    foreach ($v in $rootValues) { Set-RegDword -Path $defenderPolicy -Name $v -Value 1 }

    Write-SubProgress -Activity "Defender Disable" -Status "Creating Real-Time Protection DWORDs..." -PercentComplete 25
    if (-not (Test-Path $rtpPolicy)) { New-Item -Path $rtpPolicy -Force | Out-Null }
    $rtpValues = @(
        "DisableBehaviorMonitoring",
        "DisableOnAccesProtection",
        "DisableRealtimeMonitoring",
        "DisableScanOnRealtimeEnable"
    )
    foreach ($v in $rtpValues) { Set-RegDword -Path $rtpPolicy -Name $v -Value 1 }

    Write-SubProgress -Activity "Defender Disable" -Status "Creating Signature Updates DWORD..." -PercentComplete 35
    if (-not (Test-Path $sigPolicy)) { New-Item -Path $sigPolicy -Force | Out-Null }
    Set-RegDword -Path $sigPolicy -Name "ForceUpdateFromMU" -Value 1

    Write-SubProgress -Activity "Defender Disable" -Status "Creating Spynet DWORD..." -PercentComplete 45
    if (-not (Test-Path $spynetPolicy)) { New-Item -Path $spynetPolicy -Force | Out-Null }
    Set-RegDword -Path $spynetPolicy -Name "DisableBlockAtFirstSeen" -Value 1

    Write-SubProgress -Activity "Defender Disable" -Status "Turning off Tamper Protection..." -PercentComplete 60
    try {
        if (-not (Test-Path $featuresKey)) { New-Item -Path $featuresKey -Force | Out-Null }
        New-ItemProperty -Path $featuresKey -Name "TamperProtection" `
            -Value 4 -PropertyType DWord -Force -ErrorAction Stop | Out-Null
        Set-RegDword -Path $defenderPolicy -Name "DisableTamperProtection" -Value 1
    }
    catch {
        Add-Content -Path $errorLog -Value "TamperProtection(disable) : $($_.Exception.Message)"
    }

    Write-SubProgress -Activity "Defender Disable" -Status "Stopping/disabling Defender services..." -PercentComplete 75
    $services = @("WinDefend", "WdNisSvc", "Sense", "SecurityHealthService", "wscsvc")
    foreach ($name in $services) {
        try {
            Stop-Service -Name $name -Force -ErrorAction SilentlyContinue 2>> $errorLog
            Set-Service  -Name $name -StartupType Disabled -ErrorAction Stop 2>> $errorLog
        }
        catch {
            Add-Content -Path $errorLog -Value "$name : $($_.Exception.Message)"
        }
    }
}

function Restore-DefenderProtection {
    $defenderPolicy = "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender"
    $rtpPolicy      = "$defenderPolicy\Real-Time Protection"
    $sigPolicy      = "$defenderPolicy\Signature Updates"
    $spynetPolicy   = "$defenderPolicy\Spynet"
    $featuresKey    = "HKLM:\SOFTWARE\Microsoft\Windows Defender\Features"

    Write-SubProgress -Activity "Defender Restore" -Status "Deleting Defender root DWORDs..." -PercentComplete 10
    $rootValues = @(
        "DisableAntiSpyware",
        "DisableRealtimeMonitoring",
        "DisableAntiVirus",
        "DisableSpecialRunningModes",
        "DisableRoutinelyTackingAction",
        "ServiceKeepAlive",
        "DisableTamperProtection"
    )
    foreach ($v in $rootValues) { Remove-RegValue -Path $defenderPolicy -Name $v }

    Write-SubProgress -Activity "Defender Restore" -Status "Deleting Real-Time Protection DWORDs..." -PercentComplete 40
    $rtpValues = @(
        "DisableBehaviorMonitoring",
        "DisableOnAccesProtection",
        "DisableRealtimeMonitoring",
        "DisableScanOnRealtimeEnable"
    )
    foreach ($v in $rtpValues) { Remove-RegValue -Path $rtpPolicy -Name $v }

    Write-SubProgress -Activity "Defender Restore" -Status "Deleting Signature Updates DWORD..." -PercentComplete 60
    foreach ($v in @("ForceUpdateFromMU")) { Remove-RegValue -Path $sigPolicy -Name $v }

    Write-SubProgress -Activity "Defender Restore" -Status "Deleting Spynet DWORD..." -PercentComplete 75
    foreach ($v in @("DisableBlockAtFirstSeen")) { Remove-RegValue -Path $spynetPolicy -Name $v }

    Write-SubProgress -Activity "Defender Restore" -Status "Deleting TamperProtection DWORD..." -PercentComplete 90
    Remove-RegValue -Path $featuresKey -Name "TamperProtection"
}

$script:CurrentStep = 1
$script:BarName = 'Windows Defender'
$errorLog = "$env:TEMP\sigma_defender_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

if ($defMode -eq 'DISABLE') {
    Disable-DefenderProtection
}
elseif ($defMode -eq 'RESTORE') {
    Restore-DefenderProtection
}

Write-OverallProgress -Status "Windows Defender step complete" -SubPercent 100

# =============================================================================
# STEP 2 - REMOVE UNKNOWN + GHOST DEVICES
# =============================================================================
$script:CurrentStep = 2
$script:BarName = 'Device Cleanup'
Write-OverallProgress -Status "Device Cleanup" -SubPercent 0

$errorLog = "$env:TEMP\sigma_device_cleanup_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

Write-SubProgress -Activity "Device Cleanup" -Status "Searching for 'Unknown' status devices..." -PercentComplete 5
$unknownDevices = @(Get-PnpDevice | Where-Object { $_.Status -eq 'Unknown' })

if ($unknownDevices.Count -eq 0) {
    Write-SubProgress -Activity "Device Cleanup" -Status "No unknown devices found." -PercentComplete 25
} else {
    $i = 0; $n = $unknownDevices.Count
    foreach ($dev in $unknownDevices) {
        $i++
        $pct = 5 + [math]::Round($i / $n * 20)
        Write-SubProgress -Activity "Device Cleanup" -Status "Removing unknown: $($dev.FriendlyName) ($i/$n)" -PercentComplete $pct
        pnputil /remove-device $dev.InstanceId 2>> $errorLog | Out-Null
    }
}

Write-SubProgress -Activity "Device Cleanup" -Status "Searching for non-present 'ghost' devices..." -PercentComplete 30
$ghostDevices = @(Get-PnpDevice | Where-Object { $_.Present -eq $false })

# Pause the bar to ask about ghost devices (the only mid-run prompt in your code)
if ($ghostDevices.Count -gt 0) {
    Stop-Bar
    Clear-Host
    Write-Host ""
    Write-Host "  Ghost devices found:" -ForegroundColor Cyan
    foreach ($dev in $ghostDevices) {
        Write-Host "    - $($dev.FriendlyName) (Status: $($dev.Status))" -ForegroundColor Gray
    }
    Write-Host ""
    Write-Host "[WARNING] Removing ghost devices can break old configurations." -ForegroundColor Red
    $ghostConfirm = Read-Host "Proceed with ghost device removal? (Type 'YES' to confirm)"

    # Restart bar
    $savedPct = $script:BarPercent
    Start-Bar -Name 'Device Cleanup'
    Set-Bar -Percent (($script:CurrentStep - 1) / $script:TotalSteps * 100)

    if ($ghostConfirm -eq "YES") {
        $i = 0; $n = $ghostDevices.Count
        foreach ($dev in $ghostDevices) {
            $i++
            $pct = 30 + [math]::Round($i / $n * 45)
            Write-SubProgress -Activity "Device Cleanup" -Status "Removing ghost: $($dev.FriendlyName) ($i/$n)" -PercentComplete $pct
            pnputil /remove-device $dev.InstanceId 2>> $errorLog | Out-Null
        }
    }
} else {
    Write-SubProgress -Activity "Device Cleanup" -Status "No ghost devices found." -PercentComplete 75
}

Write-SubProgress -Activity "Device Cleanup" -Status "Rescanning for hardware changes..." -PercentComplete 95
pnputil /scan-devices 2>> $errorLog | Out-Null

Write-OverallProgress -Status "Device Cleanup complete" -SubPercent 100

# =============================================================================
# STEP 3 - TELEMETRY & TRACKING REMOVAL
# =============================================================================
$script:CurrentStep = 3
$script:BarName = 'Telemetry Removal'
Write-OverallProgress -Status "Telemetry & Tracking Removal" -SubPercent 0

$errorLog = "$env:TEMP\sigma_privacy_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

Write-SubProgress -Activity "Telemetry Removal" -Status "Removing Telemetry Registry keys..." -PercentComplete 5

$telemetryRegPaths = @(
    "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection",
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection",
    "HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Policies\DataCollection"
)
foreach ($path in $telemetryRegPaths) {
    New-Item -Path $path -Force -ErrorAction SilentlyContinue | Out-Null
    New-ItemProperty -Path $path -Name "AllowTelemetry" -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
}

New-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" -Name "Enabled" -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\PolicyManager\default\WiFi\AllowWiFiHotSpotReporting" -Name "value" -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\WcmSvc\wifinetworkmanager\config" -Name "AutoConnectAllowedOEM" -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy" -Name "TailoredExperiencesWithDiagnosticDataEnabled" -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null

Write-SubProgress -Activity "Telemetry Removal" -Status "Disabling Telemetry Services..." -PercentComplete 30
$telemetryServices = @("DiagTrack", "dmwappushservice")
foreach ($service in $telemetryServices) {
    Stop-Service $service -ErrorAction SilentlyContinue 2>> $errorLog
    Set-Service  $service -StartupType Disabled -ErrorAction SilentlyContinue 2>> $errorLog
}

Write-SubProgress -Activity "Telemetry Removal" -Status "Disabling Telemetry Scheduled Tasks..." -PercentComplete 50
$telemetryTasks = @(
    "\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser",
    "\Microsoft\Windows\Application Experience\ProgramDataUpdater",
    "\Microsoft\Windows\Application Experience\StartupAppTask",
    "\Microsoft\Windows\Customer Experience Improvement Program\Consolidator",
    "\Microsoft\Windows\Customer Experience Improvement Program\BthSQM",
    "\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip",
    "\Microsoft\Windows\Windows Error Reporting\QueueReporting"
)
foreach ($task in $telemetryTasks) {
    Disable-ScheduledTask -TaskPath (Split-Path $task -Parent) -TaskName (Split-Path $task -Leaf) -ErrorAction SilentlyContinue 2>> $errorLog
}

Write-SubProgress -Activity "Telemetry Removal" -Status "Disabling Background App Tasks (global)..." -PercentComplete 70
New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" -Name "LetAppsRunInBackground" -Value 2 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null

Write-SubProgress -Activity "Telemetry Removal" -Status "Disabling Windows Error Reporting..." -PercentComplete 85
New-Item -Path "HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting" -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting" -Name "Disabled" -Value 1 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null

Set-Service  "WerSvc" -StartupType Disabled -ErrorAction SilentlyContinue 2>> $errorLog
Stop-Service "WerSvc" -ErrorAction SilentlyContinue 2>> $errorLog

Write-SubProgress -Activity "Telemetry Removal" -Status "Disabling Task Scheduler history logging..." -PercentComplete 95
wevtutil set-log "Microsoft-Windows-TaskScheduler/Operational" /enabled:false 2>> $errorLog

Write-OverallProgress -Status "Telemetry Removal complete" -SubPercent 100

# =============================================================================
# STEP 4 - POWERCfg REGISTRY ONLY
# =============================================================================
$script:CurrentStep = 4
$script:BarName = 'PowerCfg Registry'
Write-OverallProgress -Status "PowerCfg Registry" -SubPercent 0

$errorLog = "$env:TEMP\sigma_powercfg_registry_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

function Set-RegistryValue {
    param(
        [string]$Path,
        [string]$Name,
        $Value,
        [string]$Type
    )
    try {
        if (-not (Test-Path $Path)) {
            New-Item -Path $Path -Force | Out-Null
        }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force -ErrorAction Stop | Out-Null
    }
    catch {
        Add-Content -Path $errorLog -Value $_.Exception.Message
    }
}

$regPath    = 'HKCU:\Control Panel\PowerCfg'
$globalPath = 'HKCU:\Control Panel\PowerCfg\GlobalPowerPolicy'

$policiesHex = @'
01,00,00,00,02,00,00,00,01,00,00,00,00,00,00,00,02,00,00,00,00,
00,00,00,00,00,00,00,00,00,00,00,2c,01,00,00,32,32,03,03,04,00,00,00,04,00,
00,00,00,00,00,00,00,00,00,00,84,03,00,00,2c,01,00,00,00,00,00,00,84,03,00,
00,00,01,64,64,64,64,00,00
'@

$policiesBytes = [byte[]](
    $policiesHex -split ',' |
    ForEach-Object { [Convert]::ToByte($_.Trim(), 16) }
)

if ($policiesBytes.Count -ne 80) {
    Add-Content -Path $errorLog -Value "Policies hex parsed to $($policiesBytes.Count) bytes; expected 80."
}

Write-SubProgress -Activity "PowerCfg Registry" -Status "Writing CurrentPowerPolicy = '4'..." -PercentComplete 30
Set-RegistryValue -Path $regPath -Name 'CurrentPowerPolicy' -Value '4' -Type String

Write-SubProgress -Activity "PowerCfg Registry" -Status "Writing GlobalPowerPolicy 'Policies' hex..." -PercentComplete 70
Set-RegistryValue -Path $globalPath -Name 'Policies' -Value $policiesBytes -Type Binary

Write-OverallProgress -Status "PowerCfg Registry complete" -SubPercent 100

# =============================================================================
# STEP 5 - CPU OPTIMIZATION (AC / DC)
# =============================================================================
$script:CurrentStep = 5
$script:BarName = 'CPU Optimization'
Write-OverallProgress -Status "CPU Optimization" -SubPercent 0

$errorLog = "$env:TEMP\sigma_optimization_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

$originalScheme = (powercfg -getactivescheme) -replace '.*\s([A-F0-9\-]{36}).*', '$1'

Write-SubProgress -Activity "CPU Optimization" -Status "Activating Ultimate Performance scheme..." -PercentComplete 3
powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 2>> $errorLog
powercfg -setactive       e9a42b02-d5df-448d-aa00-03f14749eb61 2>> $errorLog

$cpuSettings = @{
    "PROCTHROTTLEMIN"            = 100
    "PROCTHROTTLEMAX"            = 100
    "PERFBOOSTMODE"              = 5
    "CPMINCORES"                 = 100
    "PERFINCTHRESHOLD"           = 1
    "PERFDECREASETHRESHOLD"      = 100
    "PERFINCREASEPOLICY"         = 3
    "PERFDECREASEPOLICY"         = 0
    "RESPONSIVENESS"             = 100
    "PERFORMANCECORES"           = 0
    "PERFEPP"                    = 0
    "IDLEDEMOTE"                 = 0
    "IDLEPROMOTE"                = 100
    "PERFBOOSTPOL"               = 100
    "SHORTTHREADBOOST"           = 3
    "HETEROPOLICY"               = 0
    "PERFINCRES"                 = 0
    "PERFDECRES"                 = 0
    "RESPENABLETHRESHOLD"        = 100
    "RESPPERFFLOOR"              = 100
    "IDLESTATE"                  = 0
    "PERFAUTONOMOUS"             = 0
    "PERFAUTONOMOUSACTIVEWINDOW" = 100
    "CPMAXCORES"                 = 100
    "CPEPP"                      = 0
    "CPPARKING"                  = 0
    "CPPARKED"                   = 0
    "CPCONCURRENCY"              = 100
    "CPHEADROOM"                 = 100
    "CPLATENCY"                  = 100
    "CPLOAD"                     = 100
    "CPREQUESTS"                 = 100
    "CPRANDOM"                   = 0
    "MAXFREQ"                    = 0
    "MINFREQ"                    = 0
    "SCHEDPOLICY"                = 2
    "SHORTTHREADSCHED"           = 2
    "STARTPOLICY"                = 0
    "STOPPOLICY"                 = 0
    "HETEROEPP"                  = 0
    "HETEROPROCESSPOLICY"        = 0
    "HETEROTHREADPOLICY"         = 0
    "PERFDUTYCYCLING"            = 100
    "PERFDPC"                    = 1
    "PERFEPPBOOST"               = 100
    "PERFEPPBACKOFF"             = 100
    "PERFHISTORY"                = 0
    "PERFCHECK"                  = 0
    "PERFLATENCY"                = 100
    "PERFAUTONOMOUSFREQUENCY"    = 0
}

$cpuKeys  = @($cpuSettings.Keys)
$cpuTotal = $cpuKeys.Count
$cpuIndex = 0

foreach ($key in $cpuKeys) {
    $cpuIndex++
    $pct = 5 + [math]::Round($cpuIndex / $cpuTotal * 93)
    Write-SubProgress -Activity "CPU Optimization" -Status "Applying: $key ($cpuIndex/$cpuTotal)" -PercentComplete $pct
    powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR $key $cpuSettings[$key] 2>> $errorLog
    powercfg /setdcvalueindex SCHEME_CURRENT SUB_PROCESSOR $key $cpuSettings[$key] 2>> $errorLog
}

Write-SubProgress -Activity "CPU Optimization" -Status "Applying extra processor GUID..." -PercentComplete 98
powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR 94d3a615-a899-4ac5-ae2b-e4d8f634367f 1 2>> $errorLog
powercfg /setdcvalueindex SCHEME_CURRENT SUB_PROCESSOR 94d3a615-a899-4ac5-ae2b-e4d8f634367f 1 2>> $errorLog

Write-SubProgress -Activity "CPU Optimization" -Status "Committing power scheme..." -PercentComplete 99
powercfg -setactive SCHEME_CURRENT 2>> $errorLog

Write-OverallProgress -Status "CPU Optimization complete" -SubPercent 100
Stop-Bar

# =============================================================================
# FINAL SUMMARY - only errors are printed, plus the reboot key prompt
# =============================================================================
Clear-Host
Write-Host ""
Write-Host "========== SIGMA PERFORMANCES - SUMMARY ==========" -ForegroundColor Green
Write-Host ""

$errFiles = @(
    "$env:TEMP\sigma_defender_errors.log",
    "$env:TEMP\sigma_device_cleanup_errors.log",
    "$env:TEMP\sigma_privacy_errors.log",
    "$env:TEMP\sigma_powercfg_registry_errors.log",
    "$env:TEMP\sigma_optimization_errors.log"
)
$totalErrors = 0
foreach ($f in $errFiles) {
    if (Test-Path $f) {
        $c = (Get-Content $f | Measure-Object -Line).Lines
        if ($c -gt 0) {
            Write-Host "  [WARN] $c errors in $f" -ForegroundColor Yellow
            $totalErrors += $c
        } else {
            Remove-Item $f -Force -ErrorAction SilentlyContinue
        }
    }
}
if ($totalErrors -eq 0) {
    Write-Host "  No errors logged." -ForegroundColor Green
}
Write-Host ""
Write-Host "[SUCCESS] All optimizations applied." -ForegroundColor Green
Write-Host "[INFO] System reboot required." -ForegroundColor Yellow
Write-Host ""

# -----------------------------------------------------------------------------
# Reboot prompt - press R or Q, no Enter required
# -----------------------------------------------------------------------------
Write-Host "Press R to reboot now, or Q to quit " -NoNewline -ForegroundColor Cyan
$key = $null
while ($true) {
    $k = [Console]::ReadKey($true)
    if ($k.Key -eq 'R' -or $k.Key -eq 'r' -or $k.Key -eq 'Q' -or $k.Key -eq 'q') {
        $key = $k.Key
        break
    }
}
Write-Host ""
Write-Host ""

if ($key -eq 'R' -or $key -eq 'r') {
    shutdown /r /f /t 0
} else {
    exit 0
}
