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
# Progress helpers
# -----------------------------------------------------------------------------
function Write-OverallProgress {
    param([string]$Status, [int]$SubPercent = 0)
    $overall = [math]::Round((($script:CurrentStep - 1) + ($SubPercent / 100)) / $script:TotalSteps * 100)
    if ($overall -gt 100) { $overall = 100 }
    if ($overall -lt 0)   { $overall = 0 }
    Write-Progress -Id 0 `
        -Activity "SIGMA PERFORMANCES - All Optimizations" `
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

# -----------------------------------------------------------------------------
# Kills any lingering progress bars so they can't overwrite console text.
# Call this before every Clear-Host and before every Read-Host menu prompt.
# -----------------------------------------------------------------------------
function Reset-AllProgress {
    Write-Progress -Id 1 -ParentId 0 -Activity " " -Completed
    Write-Progress -Id 0 -Activity " " -Completed
}

# =============================================================================
# VISUAL OUTPUT HELPERS  (presentation only - no logic impact)
# =============================================================================
function Write-Banner {
    param([string]$Title, [string]$Subtitle = "")
    Reset-AllProgress
    Write-Host ""
    Write-Host ("  " + ("=" * 62)) -ForegroundColor Cyan
    Write-Host ("    " + $Title) -ForegroundColor Green
    if ($Subtitle) { Write-Host ("    " + $Subtitle) -ForegroundColor DarkGray }
    Write-Host ("  " + ("=" * 62)) -ForegroundColor Cyan
    Write-Host ""
}

function Write-StepTitle {
    param([int]$Step, [int]$Total, [string]$Title)
    Reset-AllProgress
    Write-Host ""
    Write-Host ("  " + ("-" * 62)) -ForegroundColor DarkCyan
    Write-Host ("    STEP $Step / $Total   ::   $($Title.ToUpper())") -ForegroundColor Cyan
    Write-Host ("  " + ("-" * 62)) -ForegroundColor DarkCyan
    Write-Host ""
}

function Write-ResultOK   { param([string]$Msg) Reset-AllProgress; Write-Host "    [OK]    $Msg" -ForegroundColor Green }
function Write-ResultSkip { param([string]$Msg) Reset-AllProgress; Write-Host "    [SKIP]  $Msg" -ForegroundColor Yellow }
function Write-ResultWarn { param([string]$Msg) Reset-AllProgress; Write-Host "    [WARN]  $Msg" -ForegroundColor Yellow }
function Write-ResultInfo { param([string]$Msg) Reset-AllProgress; Write-Host "    [INFO]  $Msg" -ForegroundColor Cyan }
function Write-ResultFail { param([string]$Msg) Reset-AllProgress; Write-Host "    [FAIL]  $Msg" -ForegroundColor Red }

# =============================================================================
# INTRO + SINGLE CONFIRMATION
# =============================================================================
Reset-AllProgress
Clear-Host
Write-Banner -Title "SIGMA PERFORMANCES" -Subtitle "All-in-One Optimization Suite"

Write-Host "    [!] This script will apply ALL of the following, in order:" -ForegroundColor Yellow
Write-Host ""
Write-Host "        [1]  Windows Defender    ->  Disable OR Restore (runtime choice)" -ForegroundColor White
Write-Host "        [2]  Device Cleanup      ->  Unknown + Ghost devices" -ForegroundColor White
Write-Host "        [3]  Telemetry Removal   ->  Tracking & diagnostic data" -ForegroundColor White
Write-Host "        [4]  PowerCfg Registry   ->  Power policy registry values" -ForegroundColor White
Write-Host "        [5]  CPU Optimization    ->  AC / DC processor settings" -ForegroundColor White
Write-Host ""
Write-Host "    [!] Make sure you have a System Restore point!" -ForegroundColor Red
Write-Host ""

$confirm = Read-Host "  Proceed with ALL optimizations? (Y/N)"
if ($confirm -ne "Y" -and $confirm -ne "y") {
    Write-Host ""
    Write-ResultInfo "Exiting. No changes made."
    exit 0
}

Write-Host ""
Write-Host "    [i] Applying ALL optimizations. Please wait..." -ForegroundColor Cyan
Write-Host ""

# =============================================================================
# STEP 1 - WINDOWS DEFENDER  (DISABLE  OR  RESTORE)
# =============================================================================
$script:CurrentStep = 1
Write-OverallProgress -Status "Windows Defender" -SubPercent 0

$errorLog = "$env:TEMP\sigma_defender_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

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

# -----------------------------------------------------------------------------
# Helper: silently write a DWORD (logs failures)
# -----------------------------------------------------------------------------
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

# =============================================================================
# FUNCTION 1 - DISABLE WINDOWS DEFENDER
# =============================================================================
function Disable-DefenderProtection {
    $defenderPolicy = "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender"
    $rtpPolicy      = "$defenderPolicy\Real-Time Protection"
    $sigPolicy      = "$defenderPolicy\Signature Updates"
    $spynetPolicy   = "$defenderPolicy\Spynet"
    $featuresKey    = "HKLM:\SOFTWARE\Microsoft\Windows Defender\Features"

    # --- Root DWORDs = 1 ---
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

    # --- Real-Time Protection DWORDs = 1 ---
    Write-SubProgress -Activity "Defender Disable" -Status "Creating Real-Time Protection DWORDs..." -PercentComplete 25
    if (-not (Test-Path $rtpPolicy)) { New-Item -Path $rtpPolicy -Force | Out-Null }
    $rtpValues = @(
        "DisableBehaviorMonitoring",
        "DisableOnAccesProtection",
        "DisableRealtimeMonitoring",
        "DisableScanOnRealtimeEnable"
    )
    foreach ($v in $rtpValues) { Set-RegDword -Path $rtpPolicy -Name $v -Value 1 }

    # --- Signature Updates DWORD = 1 ---
    Write-SubProgress -Activity "Defender Disable" -Status "Creating Signature Updates DWORD..." -PercentComplete 35
    if (-not (Test-Path $sigPolicy)) { New-Item -Path $sigPolicy -Force | Out-Null }
    Set-RegDword -Path $sigPolicy -Name "ForceUpdateFromMU" -Value 1

    # --- Spynet DWORD = 1 ---
    Write-SubProgress -Activity "Defender Disable" -Status "Creating Spynet DWORD..." -PercentComplete 45
    if (-not (Test-Path $spynetPolicy)) { New-Item -Path $spynetPolicy -Force | Out-Null }
    Set-RegDword -Path $spynetPolicy -Name "DisableBlockAtFirstSeen" -Value 1

    # --- Turn off Tamper Protection (best effort; may be blocked if ON) ---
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

    # --- Stop & disable Defender services ---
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

# =============================================================================
# FUNCTION 2 - RESTORE WINDOWS DEFENDER
# =============================================================================
function Restore-DefenderProtection {
    $defenderPolicy = "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender"
    $rtpPolicy      = "$defenderPolicy\Real-Time Protection"
    $sigPolicy      = "$defenderPolicy\Signature Updates"
    $spynetPolicy   = "$defenderPolicy\Spynet"
    $featuresKey    = "HKLM:\SOFTWARE\Microsoft\Windows Defender\Features"

    # --- Root DWORDs ---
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

    # --- Real-Time Protection DWORDs ---
    Write-SubProgress -Activity "Defender Restore" -Status "Deleting Real-Time Protection DWORDs..." -PercentComplete 40
    $rtpValues = @(
        "DisableBehaviorMonitoring",
        "DisableOnAccesProtection",
        "DisableRealtimeMonitoring",
        "DisableScanOnRealtimeEnable"
    )
    foreach ($v in $rtpValues) { Remove-RegValue -Path $rtpPolicy -Name $v }

    # --- Signature Updates DWORD ---
    Write-SubProgress -Activity "Defender Restore" -Status "Deleting Signature Updates DWORD..." -PercentComplete 60
    foreach ($v in @("ForceUpdateFromMU")) { Remove-RegValue -Path $sigPolicy -Name $v }

    # --- Spynet DWORD ---
    Write-SubProgress -Activity "Defender Restore" -Status "Deleting Spynet DWORD..." -PercentComplete 75
    foreach ($v in @("DisableBlockAtFirstSeen")) { Remove-RegValue -Path $spynetPolicy -Name $v }

    # --- TamperProtection DWORD (added by disable) ---
    Write-SubProgress -Activity "Defender Restore" -Status "Deleting TamperProtection DWORD..." -PercentComplete 90
    Remove-RegValue -Path $featuresKey -Name "TamperProtection"
}

# -----------------------------------------------------------------------------
# Step 1 - Runtime menu: Disable / Restore / Skip
# -----------------------------------------------------------------------------
Reset-AllProgress
Clear-Host
Write-StepTitle -Step 1 -Total 5 -Title "Windows Defender"

Write-Host "    Choose what to do with Windows Defender:" -ForegroundColor Yellow
Write-Host ""
Write-Host "        [1]  DISABLE   ->  write policy DWORDs = 1 and stop Defender services" -ForegroundColor White
Write-Host "        [2]  RESTORE   ->  delete only the DWORD values added by this script" -ForegroundColor White
Write-Host "        [3]  SKIP      ->  leave Windows Defender untouched" -ForegroundColor White
Write-Host ""
Write-Host "    Tip: use RESTORE only after you previously ran DISABLE." -ForegroundColor DarkGray
Write-Host ""

$defChoice = Read-Host "  Enter 1, 2 or 3"

switch ($defChoice) {

    "1" {
        Write-Host ""
        Write-Host "    [!] Disabling Defender removes real-time protection." -ForegroundColor Red
        $verify = Read-Host "  Type 'YES' to confirm DISABLE"
        if ($verify -eq "YES") {
            Disable-DefenderProtection
            Write-ResultOK "Windows Defender - DISABLED"
        } else {
            Write-ResultSkip "Defender disable - no confirmation provided"
        }
    }

    "2" {
        Write-Host ""
        Write-ResultInfo "Removing Defender DWORD values..."
        Restore-DefenderProtection
        Write-ResultOK "Windows Defender - RESTORED"
    }

    "3" {
        Write-ResultSkip "Windows Defender - skipped"
    }

    default {
        Write-ResultSkip "Invalid choice - Defender step skipped"
    }
}

# Error report
if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-ResultWarn "$errorCount error(s) logged - see $errorLog"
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
Write-StepTitle -Step 2 -Total 5 -Title "Device Cleanup"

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

# --- 2b. Ghost devices (with YES prompt - preserved from original) ---
Write-SubProgress -Activity "Device Cleanup" -Status "Searching for non-present 'ghost' devices..." -PercentComplete 30
$ghostDevices = @(Get-PnpDevice | Where-Object { $_.Present -eq $false })

if ($ghostDevices.Count -eq 0) {
    Write-SubProgress -Activity "Device Cleanup" -Status "No ghost devices found." -PercentComplete 75
} else {
    # Kill the progress bars before writing the ghost list to the console.
    Reset-AllProgress
    Write-Host ""
    Write-Host "    Ghost devices found:" -ForegroundColor Cyan
    foreach ($dev in $ghostDevices) {
        Write-Host "        - $($dev.FriendlyName)  (Status: $($dev.Status))" -ForegroundColor Gray
    }
    Write-Host ""
    Write-Host "    [!] Removing ghost devices can break old configurations." -ForegroundColor Red
    $ghostConfirm = Read-Host "  Proceed with ghost device removal? (Type 'YES' to confirm)"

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

# Error report (preserved from original script)
if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-ResultWarn "$errorCount error(s) logged - see $errorLog"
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
Write-StepTitle -Step 3 -Total 5 -Title "Telemetry & Tracking Removal"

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

# --- 3d. Background App tasks (global) ---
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

# Error report
if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-ResultWarn "$errorCount error(s) logged - see $errorLog"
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
Write-StepTitle -Step 4 -Total 5 -Title "PowerCfg Registry"

$errorLog = "$env:TEMP\sigma_powercfg_registry_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

# Helper (preserved from original script)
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

# --- 4a. CurrentPowerPolicy = "4" ---
Write-SubProgress -Activity "PowerCfg Registry" -Status "Writing CurrentPowerPolicy = '4'..." -PercentComplete 30
Set-RegistryValue -Path $regPath -Name 'CurrentPowerPolicy' -Value '4' -Type String

# --- 4b. GlobalPowerPolicy "Policies" hex ---
Write-SubProgress -Activity "PowerCfg Registry" -Status "Writing GlobalPowerPolicy 'Policies' hex..." -PercentComplete 70
Set-RegistryValue -Path $globalPath -Name 'Policies' -Value $policiesBytes -Type Binary

# Error report
if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-ResultWarn "$errorCount error(s) logged - see $errorLog"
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
Write-StepTitle -Step 5 -Total 5 -Title "CPU Optimization (AC / DC)"

$errorLog = "$env:TEMP\sigma_optimization_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

# Save current active power scheme GUID (preserved)
$originalScheme = (powercfg -getactivescheme) -replace '.*\s([A-F0-9\-]{36}).*', '$1'

# --- 5a. Activate Ultimate Performance power scheme ---
Write-SubProgress -Activity "CPU Optimization" -Status "Activating Ultimate Performance scheme..." -PercentComplete 3
powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 2>> $errorLog
powercfg -setactive       e9a42b02-d5df-448d-aa00-03f14749eb61 2>> $errorLog

# --- 5b. CPU / Processor settings ---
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

# --- 5c. Extra processor GUID ---
Write-SubProgress -Activity "CPU Optimization" -Status "Applying extra processor GUID..." -PercentComplete 98
powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR 94d3a615-a899-4ac5-ae2b-e4d8f634367f 1 2>> $errorLog
powercfg /setdcvalueindex SCHEME_CURRENT SUB_PROCESSOR 94d3a615-a899-4ac5-ae2b-e4d8f634367f 1 2>> $errorLog

# --- 5d. Final commit ---
Write-SubProgress -Activity "CPU Optimization" -Status "Committing power scheme..." -PercentComplete 99
powercfg -setactive SCHEME_CURRENT 2>> $errorLog

# Error report
if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-ResultWarn "$errorCount error(s) logged - see $errorLog"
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
Write-Banner -Title "SIGMA PERFORMANCES - SUMMARY" -Subtitle "All optimizations applied"

Write-Host "    [OK]   [1/5]  Windows Defender (disable / restore)" -ForegroundColor Green
Write-Host "    [OK]   [2/5]  Device Cleanup"                      -ForegroundColor Green
Write-Host "    [OK]   [3/5]  Telemetry & Tracking Removal"         -ForegroundColor Green
Write-Host "    [OK]   [4/5]  PowerCfg Registry"                    -ForegroundColor Green
Write-Host "    [OK]   [5/5]  CPU Optimization"                     -ForegroundColor Green
Write-Host ""
Write-Host "    [OK]   All optimizations applied." -ForegroundColor Green
Write-Host "    [!!]   System reboot required."   -ForegroundColor Yellow
Write-Host ""
Write-Host "    I hope you created a restore point!" -ForegroundColor Magenta
Write-Host "    Have a good day!"                    -ForegroundColor Cyan
Write-Host ""

# =============================================================================
# REBOOT PROMPT
# =============================================================================
Write-Host ("  " + ("-" * 62)) -ForegroundColor DarkCyan
$rebootChoice = Read-Host "  Press 'R' to reboot now, or 'Q' to quit"

if ($rebootChoice -eq "R" -or $rebootChoice -eq "r") {
    shutdown /r /f /t 0
} else {
    exit 0
}
