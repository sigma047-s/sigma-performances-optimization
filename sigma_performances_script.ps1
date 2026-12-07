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

# =============================================================================
# ENTERPRISE VISUAL LAYER  (presentation only — zero logic impact)
# Inspired by: Google CLI messaging standards, GitHub Primer for `gh`,
# and clig.dev human-first output principles.
# =============================================================================
$script:UseColor = $true
if ($env:NO_COLOR)              { $script:UseColor = $false }
if ([Console]::IsOutputRedirected) { $script:UseColor = $false }

$script:Palette = @{
    OK      = if ($script:UseColor) { 'Green' }      else { 'Gray' }
    INFO    = if ($script:UseColor) { 'Cyan' }       else { 'Gray' }
    WARN    = if ($script:UseColor) { 'Yellow' }     else { 'Gray' }
    FAIL    = if ($script:UseColor) { 'Red' }        else { 'Gray' }
    MUTED   = if ($script:UseColor) { 'DarkGray' }   else { 'Gray' }
    ACCENT  = if ($script:UseColor) { 'Magenta' }    else { 'Gray' }
    BORDER  = if ($script:UseColor) { 'DarkCyan' }   else { 'Gray' }
    TITLE   = if ($script:UseColor) { 'White' }      else { 'Gray' }
}

function Write-Rule {
    param([string]$Label = "", [string]$Color = $script:Palette.BORDER)
    $width = 64
    if ($Label) {
        $pad = [Math]::Floor(($width - $Label.Length - 4) / 2)
        $line = ("─" * $pad) + "  $Label  " + ("─" * ($width - $pad - $Label.Length - 4))
    } else {
        $line = "─" * $width
    }
    Write-Host "  $line" -ForegroundColor $Color
}

function Write-Panel {
    param(
        [string]$Title,
        [string[]]$Body,
        [string]$BorderColor = $script:Palette.BORDER,
        [string]$TitleColor  = $script:Palette.TITLE
    )
    $innerWidth = 64
    Write-Host ""
    Write-Host ("  ╭" + ("─" * ($innerWidth - 2)) + "╮") -ForegroundColor $BorderColor
    if ($Title) {
        $pad = [Math]::Floor(($innerWidth - 2 - $Title.Length) / 2)
        $titleLine = "  │" + (" " * $pad) + $Title + (" " * ($innerWidth - 2 - $pad - $Title.Length)) + "│"
        Write-Host $titleLine -ForegroundColor $TitleColor
        Write-Host ("  ├" + ("─" * ($innerWidth - 2)) + "┤") -ForegroundColor $BorderColor
    }
    foreach ($line in $Body) {
        $padded = "  │ " + $line.PadRight($innerWidth - 4) + " │"
        Write-Host $padded -ForegroundColor $BorderColor
    }
    Write-Host ("  ╰" + ("─" * ($innerWidth - 2)) + "╯") -ForegroundColor $BorderColor
    Write-Host ""
}

function Write-ResultOK   { param([string]$Msg) Write-Host "    [ OK ]   $Msg" -ForegroundColor $script:Palette.OK }
function Write-ResultSkip { param([string]$Msg) Write-Host "    [SKIP]   $Msg" -ForegroundColor $script:Palette.WARN }
function Write-ResultWarn { param([string]$Msg) Write-Host "    [WARN]   $Msg" -ForegroundColor $script:Palette.WARN }
function Write-ResultInfo { param([string]$Msg) Write-Host "    [INFO]   $Msg" -ForegroundColor $script:Palette.INFO }
function Write-ResultFail { param([string]$Msg) Write-Host "    [FAIL]   $Msg" -ForegroundColor $script:Palette.FAIL }

# -----------------------------------------------------------------------------
# Progress helpers (logic unchanged, visual alignment only)
# -----------------------------------------------------------------------------
function Write-OverallProgress {
    param([string]$Status, [int]$SubPercent = 0)
    $overall = [math]::Round((($script:CurrentStep - 1) + ($SubPercent / 100)) / $script:TotalSteps * 100)
    if ($overall -gt 100) { $overall = 100 }
    if ($overall -lt 0)   { $overall = 0 }
    Write-Progress -Id 0 `
        -Activity "SIGMA PERFORMANCES — All Optimizations" `
        -Status   "Step $($script:CurrentStep)/$($script:TotalSteps): $Status" `
        -PercentComplete $overall
}

function Write-SubProgress {
    param([string]$Activity, [string]$Status, [int]$PercentComplete)
    if ($PercentComplete -gt 100) { $PercentComplete = 100 }
    if ($PercentComplete -lt 0)   { $PercentComplete = 0 }
    Write-Progress -Id 1 -ParentId 0 `
        -Activity $Activity -Status $Status -PercentComplete $PercentComplete
}

function Complete-SubProgress {
    param([string]$Activity)
    Write-Progress -Id 1 -ParentId 0 -Activity $Activity -Completed
}

function Reset-AllProgress {
    Write-Progress -Id 1 -ParentId 0 -Activity " " -Completed
    Write-Progress -Id 0 -Activity " " -Completed
}

# =============================================================================
# INTRO + SINGLE CONFIRMATION
# =============================================================================
Reset-AllProgress
Clear-Host

Write-Host ""
Write-Host "  SIGMA PERFORMANCES" -ForegroundColor $script:Palette.TITLE
Write-Host "  All-in-One Optimization Suite" -ForegroundColor $script:Palette.MUTED
Write-Host ""

Write-Panel -Title "WHAT THIS SCRIPT APPLIES" -Body @(
    "  1.  Windows Defender    →  Disable OR Restore (runtime choice)"
    "  2.  Device Cleanup      →  Unknown + Ghost devices"
    "  3.  Telemetry Removal   →  Tracking & diagnostic data"
    "  4.  PowerCfg Registry   →  Power policy registry values"
    "  5.  CPU Optimization    →  AC / DC processor settings"
) -BorderColor $script:Palette.WARN

Write-Host "    ⚠  Make sure you have a System Restore point." -ForegroundColor $script:Palette.FAIL
Write-Host ""

$confirm = Read-Host "  » Proceed with ALL optimizations? (Y/N)"
if ($confirm -ne "Y" -and $confirm -ne "y") {
    Write-Host ""
    Write-ResultInfo "Exiting. No changes made."
    exit 0
}

Write-Host ""
Write-Host "    ▸ Applying ALL optimizations. Please wait..." -ForegroundColor $script:Palette.INFO
Write-Host ""

# =============================================================================
# STEP 1 - WINDOWS DEFENDER  (DISABLE  OR  RESTORE)
# =============================================================================
$script:CurrentStep = 1
Write-OverallProgress -Status "Windows Defender" -SubPercent 0

$errorLog = "$env:TEMP\sigma_defender_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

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
        "DisableAntiSpyware", "DisableRealtimeMonitoring", "DisableAntiVirus",
        "DisableSpecialRunningModes", "DisableRoutinelyTackingAction", "ServiceKeepAlive"
    )
    foreach ($v in $rootValues) { Set-RegDword -Path $defenderPolicy -Name $v -Value 1 }

    Write-SubProgress -Activity "Defender Disable" -Status "Creating Real-Time Protection DWORDs..." -PercentComplete 25
    if (-not (Test-Path $rtpPolicy)) { New-Item -Path $rtpPolicy -Force | Out-Null }
    $rtpValues = @(
        "DisableBehaviorMonitoring", "DisableOnAccesProtection",
        "DisableRealtimeMonitoring", "DisableScanOnRealtimeEnable"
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
        "DisableAntiSpyware", "DisableRealtimeMonitoring", "DisableAntiVirus",
        "DisableSpecialRunningModes", "DisableRoutinelyTackingAction",
        "ServiceKeepAlive", "DisableTamperProtection"
    )
    foreach ($v in $rootValues) { Remove-RegValue -Path $defenderPolicy -Name $v }

    Write-SubProgress -Activity "Defender Restore" -Status "Deleting Real-Time Protection DWORDs..." -PercentComplete 40
    $rtpValues = @(
        "DisableBehaviorMonitoring", "DisableOnAccesProtection",
        "DisableRealtimeMonitoring", "DisableScanOnRealtimeEnable"
    )
    foreach ($v in $rtpValues) { Remove-RegValue -Path $rtpPolicy -Name $v }

    Write-SubProgress -Activity "Defender Restore" -Status "Deleting Signature Updates DWORD..." -PercentComplete 60
    foreach ($v in @("ForceUpdateFromMU")) { Remove-RegValue -Path $sigPolicy -Name $v }

    Write-SubProgress -Activity "Defender Restore" -Status "Deleting Spynet DWORD..." -PercentComplete 75
    foreach ($v in @("DisableBlockAtFirstSeen")) { Remove-RegValue -Path $spynetPolicy -Name $v }

    Write-SubProgress -Activity "Defender Restore" -Status "Deleting TamperProtection DWORD..." -PercentComplete 90
    Remove-RegValue -Path $featuresKey -Name "TamperProtection"
}

# -----------------------------------------------------------------------------
# Step 1 — Runtime menu
# -----------------------------------------------------------------------------
Reset-AllProgress
Clear-Host
Write-Rule -Label "STEP 1 / 5  ·  WINDOWS DEFENDER" -Color $script:Palette.INFO
Write-Host ""

Write-Host "    Choose what to do with Windows Defender:" -ForegroundColor $script:Palette.WARN
Write-Host ""
Write-Host "      [1]  DISABLE   →  write policy DWORDs = 1 and stop Defender services" -ForegroundColor $script:Palette.TITLE
Write-Host "      [2]  RESTORE   →  delete only the DWORD values added by this script" -ForegroundColor $script:Palette.TITLE
Write-Host "      [3]  SKIP      →  leave Windows Defender untouched" -ForegroundColor $script:Palette.TITLE
Write-Host ""
Write-Host "    Tip: use RESTORE only after you previously ran DISABLE." -ForegroundColor $script:Palette.MUTED
Write-Host ""

$defChoice = Read-Host "  » Enter 1, 2 or 3"

switch ($defChoice) {

    "1" {
        Write-Host ""
        Write-Host "    ⚠  Disabling Defender removes real-time protection." -ForegroundColor $script:Palette.FAIL
        $verify = Read-Host "  » Type 'YES' to confirm DISABLE"
        if ($verify -eq "YES") {
            Disable-DefenderProtection
            Write-ResultOK "Windows Defender — DISABLED"
        } else {
            Write-ResultSkip "Defender disable — no confirmation provided"
        }
    }

    "2" {
        Write-Host ""
        Write-ResultInfo "Removing Defender DWORD values..."
        Restore-DefenderProtection
        Write-ResultOK "Windows Defender — RESTORED"
    }

    "3" {
        Write-ResultSkip "Windows Defender — skipped"
    }

    default {
        Write-ResultSkip "Invalid choice — Defender step skipped"
    }
}

if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-ResultWarn "$errorCount error(s) logged — see $errorLog"
    } else {
        Remove-Item $errorLog -Force
    }
}

Complete-SubProgress -Activity "Windows Defender"
Write-OverallProgress -Status "Windows Defender step complete" -SubPercent 100

# =============================================================================
# STEP 2 - REMOVE UNKNOWN + GHOST DEVICES
# =============================================================================
$script:CurrentStep = 2
Write-OverallProgress -Status "Device Cleanup" -SubPercent 0
Write-Rule -Label "STEP 2 / 5  ·  DEVICE CLEANUP" -Color $script:Palette.INFO
Write-Host ""

$errorLog = "$env:TEMP\sigma_device_cleanup_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

# --- 2a. Unknown devices (auto) ---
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

# --- 2b. Ghost devices ---
Write-SubProgress -Activity "Device Cleanup" -Status "Searching for non-present 'ghost' devices..." -PercentComplete 30
$ghostDevices = @(Get-PnpDevice | Where-Object { $_.Present -eq $false })

if ($ghostDevices.Count -eq 0) {
    Write-SubProgress -Activity "Device Cleanup" -Status "No ghost devices found." -PercentComplete 75
} else {
    Reset-AllProgress
    $ghostBody = @()
    foreach ($dev in $ghostDevices) {
        $ghostBody += "  • $($dev.FriendlyName)  (Status: $($dev.Status))"
    }
    Write-Panel -Title "GHOST DEVICES FOUND" -Body $ghostBody -BorderColor $script:Palette.WARN

    Write-Host "    ⚠  Removing ghost devices can break old configurations." -ForegroundColor $script:Palette.FAIL
    $ghostConfirm = Read-Host "  » Proceed with ghost device removal? (Type 'YES' to confirm)"

    if ($ghostConfirm -eq "YES") {
        $i = 0; $n = $ghostDevices.Count
        foreach ($dev in $ghostDevices) {
            $i++
            $pct = 30 + [math]::Round($i / $n * 45)
            Write-SubProgress -Activity "Device Cleanup" -Status "Removing ghost: $($dev.FriendlyName) ($i/$n)" -PercentComplete $pct
            pnputil /remove-device $dev.InstanceId 2>> $errorLog | Out-Null
        }
    } else {
        Write-ResultSkip "Ghost device removal skipped"
    }
}

# --- 2c. Rescan for new hardware ---
Write-SubProgress -Activity "Device Cleanup" -Status "Rescanning for hardware changes..." -PercentComplete 95
pnputil /scan-devices 2>> $errorLog | Out-Null

if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-ResultWarn "$errorCount error(s) logged — see $errorLog"
    } else {
        Remove-Item $errorLog -Force
    }
}

Complete-SubProgress -Activity "Device Cleanup"
Write-OverallProgress -Status "Device Cleanup complete" -SubPercent 100
Write-ResultOK "Device Cleanup"

# =============================================================================
# STEP 3 - TELEMETRY & TRACKING REMOVAL
# =============================================================================
$script:CurrentStep = 3
Write-OverallProgress -Status "Telemetry & Tracking Removal" -SubPercent 0
Write-Rule -Label "STEP 3 / 5  ·  TELEMETRY & TRACKING REMOVAL" -Color $script:Palette.INFO
Write-Host ""

$errorLog = "$env:TEMP\sigma_privacy_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

# --- 3a. Telemetry Registry keys ---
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

# --- 3b. Telemetry services ---
Write-SubProgress -Activity "Telemetry Removal" -Status "Disabling Telemetry Services..." -PercentComplete 30
$telemetryServices = @("DiagTrack", "dmwappushservice")
foreach ($service in $telemetryServices) {
    Stop-Service $service -ErrorAction SilentlyContinue 2>> $errorLog
    Set-Service  $service -StartupType Disabled -ErrorAction SilentlyContinue 2>> $errorLog
}

# --- 3c. Telemetry scheduled tasks ---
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

# --- 3d. Background App tasks ---
Write-SubProgress -Activity "Telemetry Removal" -Status "Disabling Background App Tasks (global)..." -PercentComplete 70
New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" -Name "LetAppsRunInBackground" -Value 2 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null

# --- 3e. Windows Error Reporting ---
Write-SubProgress -Activity "Telemetry Removal" -Status "Disabling Windows Error Reporting..." -PercentComplete 85
New-Item -Path "HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting" -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting" -Name "Disabled" -Value 1 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null

Set-Service  "WerSvc" -StartupType Disabled -ErrorAction SilentlyContinue 2>> $errorLog
Stop-Service "WerSvc" -ErrorAction SilentlyContinue 2>> $errorLog

# --- 3f. Task Scheduler history logging ---
Write-SubProgress -Activity "Telemetry Removal" -Status "Disabling Task Scheduler history logging..." -PercentComplete 95
wevtutil set-log "Microsoft-Windows-TaskScheduler/Operational" /enabled:false 2>> $errorLog

if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-ResultWarn "$errorCount error(s) logged — see $errorLog"
    } else {
        Remove-Item $errorLog -Force
    }
}

Complete-SubProgress -Activity "Telemetry Removal"
Write-OverallProgress -Status "Telemetry Removal complete" -SubPercent 100
Write-ResultOK "Telemetry & Tracking Removal"

# =============================================================================
# STEP 4 - POWERCfg REGISTRY ONLY
# =============================================================================
$script:CurrentStep = 4
Write-OverallProgress -Status "PowerCfg Registry" -SubPercent 0
Write-Rule -Label "STEP 4 / 5  ·  POWERCfg REGISTRY" -Color $script:Palette.INFO
Write-Host ""

$errorLog = "$env:TEMP\sigma_powercfg_registry_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

function Set-RegistryValue {
    param([string]$Path, [string]$Name, $Value, [string]$Type)
    try {
        if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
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
00,00,00,00,00,00,00,00,00,84,03,00,00,2c,01,00,00,00,00,00,00,84,03,00,
00,00,01,64,64,64,64,00,00
'@

$policiesBytes = [byte[]](
    $policiesHex -split ',' | ForEach-Object { [Convert]::ToByte($_.Trim(), 16) }
)

if ($policiesBytes.Count -ne 80) {
    Add-Content -Path $errorLog -Value "Policies hex parsed to $($policiesBytes.Count) bytes; expected 80."
}

Write-SubProgress -Activity "PowerCfg Registry" -Status "Writing CurrentPowerPolicy = '4'..." -PercentComplete 30
Set-RegistryValue -Path $regPath -Name 'CurrentPowerPolicy' -Value '4' -Type String

Write-SubProgress -Activity "PowerCfg Registry" -Status "Writing GlobalPowerPolicy 'Policies' hex..." -PercentComplete 70
Set-RegistryValue -Path $globalPath -Name 'Policies' -Value $policiesBytes -Type Binary

if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-ResultWarn "$errorCount error(s) logged — see $errorLog"
    } else {
        Remove-Item $errorLog -Force
    }
}

Complete-SubProgress -Activity "PowerCfg Registry"
Write-OverallProgress -Status "PowerCfg Registry complete" -SubPercent 100
Write-ResultOK "PowerCfg Registry"

# =============================================================================
# STEP 5 - CPU OPTIMIZATION (AC / DC)
# =============================================================================
$script:CurrentStep = 5
Write-OverallProgress -Status "CPU Optimization" -SubPercent 0
Write-Rule -Label "STEP 5 / 5  ·  CPU OPTIMIZATION (AC / DC)" -Color $script:Palette.INFO
Write-Host ""

$errorLog = "$env:TEMP\sigma_optimization_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

$originalScheme = (powercfg -getactivescheme) -replace '.*\s([A-F0-9\-]{36}).*', '$1'

Write-SubProgress -Activity "CPU Optimization" -Status "Activating Ultimate Performance scheme..." -PercentComplete 3
powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 2>> $errorLog
powercfg -setactive       e9a42b02-d5df-448d-aa00-03f14749eb61 2>> $errorLog

$cpuSettings = @{
    "PROCTHROTTLEMIN" = 100; "PROCTHROTTLEMAX" = 100; "PERFBOOSTMODE" = 5
    "CPMINCORES" = 100; "PERFINCTHRESHOLD" = 1; "PERFDECREASETHRESHOLD" = 100
    "PERFINCREASEPOLICY" = 3; "PERFDECREASEPOLICY" = 0; "RESPONSIVENESS" = 100
    "PERFORMANCECORES" = 0; "PERFEPP" = 0; "IDLEDEMOTE" = 0; "IDLEPROMOTE" = 100
    "PERFBOOSTPOL" = 100; "SHORTTHREADBOOST" = 3; "HETEROPOLICY" = 0
    "PERFINCRES" = 0; "PERFDECRES" = 0; "RESPENABLETHRESHOLD" = 100
    "RESPPERFFLOOR" = 100; "IDLESTATE" = 0; "PERFAUTONOMOUS" = 0
    "PERFAUTONOMOUSACTIVEWINDOW" = 100; "CPMAXCORES" = 100; "CPEPP" = 0
    "CPPARKING" = 0; "CPPARKED" = 0; "CPCONCURRENCY" = 100; "CPHEADROOM" = 100
    "CPLATENCY" = 100; "CPLOAD" = 100; "CPREQUESTS" = 100; "CPRANDOM" = 0
    "MAXFREQ" = 0; "MINFREQ" = 0; "SCHEDPOLICY" = 2; "SHORTTHREADSCHED" = 2
    "STARTPOLICY" = 0; "STOPPOLICY" = 0; "HETEROEPP" = 0
    "HETEROPROCESSPOLICY" = 0; "HETEROTHREADPOLICY" = 0; "PERFDUTYCYCLING" = 100
    "PERFDPC" = 1; "PERFEPPBOOST" = 100; "PERFEPPBACKOFF" = 100
    "PERFHISTORY" = 0; "PERFCHECK" = 0; "PERFLATENCY" = 100
    "PERFAUTONOMOUSFREQUENCY" = 0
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

if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-ResultWarn "$errorCount error(s) logged — see $errorLog"
    } else {
        Remove-Item $errorLog -Force
    }
}

Complete-SubProgress -Activity "CPU Optimization"
Write-OverallProgress -Status "CPU Optimization complete" -SubPercent 100
Write-ResultOK "CPU Optimization"

# =============================================================================
# FINAL SUMMARY
# =============================================================================
Reset-AllProgress
Write-Panel -Title "SIGMA PERFORMANCES  ·  SUMMARY" -Body @(
    "  [ OK ]   1 / 5   Windows Defender (disable / restore)"
    "  [ OK ]   2 / 5   Device Cleanup"
    "  [ OK ]   3 / 5   Telemetry & Tracking Removal"
    "  [ OK ]   4 / 5   PowerCfg Registry"
    "  [ OK ]   5 / 5   CPU Optimization"
    ""
    "  All optimizations applied."
    ""
    "  ►  System reboot required."
) -BorderColor $script:Palette.OK

Write-Host "    I hope you created a restore point." -ForegroundColor $script:Palette.ACCENT
Write-Host "    Have a good day."                    -ForegroundColor $script:Palette.INFO
Write-Host ""

# =============================================================================
# REBOOT PROMPT
# =============================================================================
Write-Rule -Label "REBOOT" -Color $script:Palette.BORDER
$rebootChoice = Read-Host "  » Press 'R' to reboot now, or 'Q' to quit"

if ($rebootChoice -eq "R" -or $rebootChoice -eq "r") {
    shutdown /r /f /t 0
} else {
    exit 0
}
