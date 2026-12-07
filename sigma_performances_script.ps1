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
# Visual theme
# -----------------------------------------------------------------------------
$script:T = @{
    Primary = "`e[38;2;100;160;220m"
    Success = "`e[38;2;80;220;160m"
    Error   = "`e[38;2;230;100;100m"
    Warning = "`e[38;2;230;190;80m"
    Info    = "`e[38;2;100;160;220m"
    Muted   = "`e[38;2;120;120;136m"
    Bezel   = "`e[38;2;55;55;65m"
    Reset   = "`e[0m"
}
$script:Spinner  = @('⠋','⠙','⠹','⠸','⠼','⠴','⠦','⠧','⠇','⠏')
$script:SpinIdx  = 0
$script:BarState = @{
    Active   = $false
    Top      = 0
    Percent  = 0
    Activity = ''
    Status   = ''
    Start    = Get-Date
    Last     = [datetime]::MinValue
}

function Write-Separator {
    param([int]$Width = 60)
    Write-Host ($script:T.Bezel + ('─' * $Width) + $script:T.Reset)
}

function Write-Banner {
    param([string]$Title, [string]$Subtitle)
    $w = 60
    Write-Host ''
    Write-Host ($script:T.Primary + ('╔' + ('═' * ($w - 2)) + '╗') + $script:T.Reset)
    Write-Host ($script:T.Primary + '║ ' + $script:T.Reset + $Title.PadRight($w - 4) + $script:T.Primary + ' ║' + $script:T.Reset)
    if ($Subtitle) {
        Write-Host ($script:T.Primary + '║ ' + $script:T.Muted + $Subtitle.PadRight($w - 4) + $script:T.Primary + ' ║' + $script:T.Reset)
    }
    Write-Host ($script:T.Primary + ('╚' + ('═' * ($w - 2)) + '╝') + $script:T.Reset)
    Write-Host ''
}

function Write-Header {
    param([string]$Text)
    Write-Host ''
    Write-Host ($script:T.Primary + $Text.ToUpper() + $script:T.Reset)
    Write-Separator -Width 60
}

function Write-Label {
    param([string]$Key, [string]$Value)
    Write-Host ($script:T.Muted + $Key.PadRight(6) + $script:T.Reset + $Value)
}

function Write-Status {
    param([string]$Message, [string]$Kind = 'Info')
    $icon = switch ($Kind) {
        'Success'  { '✓' }
        'Error'    { '✗' }
        'Warn'     { '!' }
        'Complete' { '✓' }
        default    { '›' }
    }
    $color = switch ($Kind) {
        'Success'  { $script:T.Success }
        'Error'    { $script:T.Error }
        'Warn'     { $script:T.Warning }
        'Complete' { $script:T.Success }
        default    { $script:T.Info }
    }
    Write-Host ($color + "  $icon " + $script:T.Reset + $Message)
}

function Write-Step {
    param([string]$Text, [switch]$Done, [switch]$Sub)
    $mark = if ($Done) { '✓' } elseif ($Sub) { '▸' } else { '◌' }
    $col  = if ($Done) { $script:T.Success } elseif ($Sub) { $script:T.Muted } else { $script:T.Info }
    Write-Host ($col + "  $mark " + $script:T.Reset + $Text)
}

function Show-Bar {
    param([string]$Activity, [int]$Percent, [string]$Status)

    if ($Percent -gt 100) { $Percent = 100 }
    if ($Percent -lt 0)   { $Percent = 0 }

    if (-not $script:BarState.Active) {
        Clear-Host
        Write-Host ''
        Write-Host ''
        Write-Host ''
        $script:BarState.Active  = $true
        $script:BarState.Top     = [Console]::CursorTop - 1
        $script:BarState.Start   = Get-Date
        $script:BarState.Percent = 0
    }

    if ($Percent -gt $script:BarState.Percent) { $script:BarState.Percent = $Percent }
    $now = Get-Date
    if (($now - $script:BarState.Last).TotalMilliseconds -lt 80) { return }
    $script:BarState.Last = $now

    $w = 100
    try { $w = [Console]::WindowWidth } catch {}
    if ($w -lt 60)  { $w = 60 }
    if ($w -gt 160) { $w = 160 }

    $pct     = $script:BarState.Percent
    $elapsed = (Get-Date) - $script:BarState.Start
    $spin    = $script:Spinner[$script:SpinIdx++ % $script:Spinner.Count]

    $eta = '--'
    if ($pct -gt 0) {
        $total = $elapsed.TotalSeconds / ($pct / 100.0)
        $left  = $total - $elapsed.TotalSeconds
        if ($left -le 1) { $eta = 'now' } else { $eta = '{0:0.0}s' -f $left }
    }

    $suffix = (' {0,3}%  {1:0.0}s / {2}' -f $pct, $elapsed.TotalSeconds, $eta)
    $prefix = "  $spin ["
    $barW   = $w - $prefix.Length - $suffix.Length - 2
    if ($barW -lt 20) { $barW = 20 }

    $filled = [math]::Round($barW * $pct / 100.0)
    $fill   = ($script:T.Success + ('█' * $filled) + $script:T.Bezel + ('░' * ($barW - $filled)) + $script:T.Reset)

    $l0 = "  " + $script:T.Primary + "SIGMA PERFORMANCES" + $script:T.Reset
    $l1 = $prefix + $fill + "]" + $suffix
    $l2 = "  " + $script:T.Muted + $Activity + $script:T.Reset
    if ($Status) { $l2 += "  " + $script:T.Muted + "· " + $Status + $script:T.Reset }

    try {
        [Console]::SetCursorPosition(0, $script:BarState.Top - 2); Write-Host ($l0) -NoNewline
        [Console]::SetCursorPosition(0, $script:BarState.Top - 1); Write-Host ($l1) -NoNewline
        [Console]::SetCursorPosition(0, $script:BarState.Top);     Write-Host ($l2) -NoNewline
        [Console]::SetCursorPosition(0, $script:BarState.Top + 2)
    } catch {}
}

function Write-BarProgress {
    param([string]$Activity, [int]$Percent = -1, [string]$Status, [switch]$Complete)
    if ($Complete) {
        if ($script:BarState.Active) {
            Show-Bar -Activity '' -Percent 100 -Status 'Complete'
            $script:BarState.Active = $false
        }
        return
    }
    Show-Bar -Activity $Activity -Percent $Percent -Status $Status
}

# -----------------------------------------------------------------------------
# Progress helpers
# -----------------------------------------------------------------------------
function Write-OverallProgress {
    param([string]$Status, [int]$SubPercent = 0)
    $overall = [math]::Round((($script:CurrentStep - 1) + ($SubPercent / 100)) / $script:TotalSteps * 100)
    if ($overall -gt 100) { $overall = 100 }
    if ($overall -lt 0)   { $overall = 0 }
    Write-BarProgress -Activity "Step $($script:CurrentStep)/$($script:TotalSteps)" -Percent $overall -Status $Status
}

function Write-SubProgress {
    param([string]$Activity, [string]$Status, [int]$PercentComplete)
    if ($PercentComplete -gt 100) { $PercentComplete = 100 }
    if ($PercentComplete -lt 0)   { $PercentComplete = 0 }
    $overall = [math]::Round((($script:CurrentStep - 1) + ($PercentComplete / 100)) / $script:TotalSteps * 100)
    Write-BarProgress -Activity $Activity -Percent $overall -Status $Status
}

function Complete-SubProgress {
    param([string]$Activity)
}

function Reset-AllProgress {
    Write-BarProgress -Activity ' ' -Complete
}

# =============================================================================
# INTRO + SINGLE CONFIRMATION
# =============================================================================
Reset-AllProgress
Clear-Host
Write-Banner 'SIGMA PERFORMANCES' -Subtitle 'All-in-One Optimization Suite'
Write-Header 'What will be applied'
Write-Label '1.' 'Windows Defender  -> Disable OR Restore (you choose at runtime)'
Write-Label '2.' 'Device Cleanup    (Unknown + Ghost devices)'
Write-Label '3.' 'Telemetry & Tracking Removal'
Write-Label '4.' 'PowerCfg Registry values'
Write-Label '5.' 'CPU Optimization  (AC / DC)'
Write-Host ''
Write-Status 'Make sure you have a System Restore point!' Warn
Write-Host ''

$confirm = Read-Host "Proceed with ALL optimizations? (Y/N)"
if ($confirm -ne "Y" -and $confirm -ne "y") {
    Write-Status 'Exiting. No changes made.' Info
    exit 0
}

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

Reset-AllProgress
Clear-Host
Write-Banner 'STEP 1 - WINDOWS DEFENDER' -Subtitle 'Choose action'
Write-Label '1)' 'DISABLE  - write policy DWORDs = 1 and stop Defender services'
Write-Label '2)' 'RESTORE  - delete only the DWORD values added by this script'
Write-Label '3)' 'SKIP     - leave Windows Defender untouched'
Write-Host ''
Write-Status 'Use RESTORE only after you previously ran DISABLE.' Info
Write-Host ''

$defChoice = Read-Host "Enter 1, 2 or 3"

switch ($defChoice) {

    "1" {
        Write-Host ""
        Write-Status 'Disabling Defender removes real-time protection.' Warn
        $verify = Read-Host "Type 'YES' to confirm DISABLE"
        if ($verify -eq "YES") {
            Disable-DefenderProtection
            Write-Step '[1/5] Windows Defender - DISABLED' -Done
        } else {
            Write-Status 'Defender disable skipped (no confirmation).' Warn
        }
    }

    "2" {
        Write-Host ""
        Write-Status 'Removing Defender DWORD values...' Info
        Restore-DefenderProtection
        Write-Step '[1/5] Windows Defender - RESTORED' -Done
    }

    "3" {
        Write-Status 'Defender step skipped.' Warn
    }

    default {
        Write-Status 'Invalid choice. Defender step skipped.' Warn
    }
}

if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-Status "$errorCount errors occurred. Check log: $errorLog" Warn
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

if ($ghostDevices.Count -eq 0) {
    Write-SubProgress -Activity "Device Cleanup" -Status "No ghost devices found." -PercentComplete 75
} else {
    Reset-AllProgress
    Clear-Host
    Write-Banner 'STEP 2 - GHOST DEVICES' -Subtitle "$($ghostDevices.Count) non-present devices found"
    foreach ($dev in $ghostDevices) {
        Write-Step "$($dev.FriendlyName) (Status: $($dev.Status))" -Sub
    }
    Write-Host ''
    Write-Status 'Removing ghost devices can break old configurations.' Warn
    Write-Host ''
    $ghostConfirm = Read-Host "Proceed with ghost device removal? (Type 'YES' to confirm)"

    if ($ghostConfirm -eq "YES") {
        $i = 0; $n = $ghostDevices.Count
        foreach ($dev in $ghostDevices) {
            $i++
            $pct = 30 + [math]::Round($i / $n * 45)
            Write-SubProgress -Activity "Device Cleanup" -Status "Removing ghost: $($dev.FriendlyName) ($i/$n)" -PercentComplete $pct
            pnputil /remove-device $dev.InstanceId 2>> $errorLog | Out-Null
        }
    } else {
        Write-Status 'Ghost device removal skipped.' Warn
    }
}

Write-SubProgress -Activity "Device Cleanup" -Status "Rescanning for hardware changes..." -PercentComplete 95
pnputil /scan-devices 2>> $errorLog | Out-Null

if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-Status "$errorCount errors occurred. Check log: $errorLog" Warn
    } else {
        Remove-Item $errorLog -Force
    }
}

Complete-SubProgress -Activity "Device Cleanup"
Write-OverallProgress -Status "Device Cleanup complete" -SubPercent 100
Write-Step '[2/5] Device Cleanup' -Done

# =============================================================================
# STEP 3 - TELEMETRY & TRACKING REMOVAL
# =============================================================================
$script:CurrentStep = 3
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

if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-Status "$errorCount errors occurred. Check log: $errorLog" Warn
    } else {
        Remove-Item $errorLog -Force
    }
}

Complete-SubProgress -Activity "Telemetry Removal"
Write-OverallProgress -Status "Telemetry Removal complete" -SubPercent 100
Write-Step '[3/5] Telemetry & Tracking Removal' -Done

# =============================================================================
# STEP 4 - POWERCfg REGISTRY ONLY
# =============================================================================
$script:CurrentStep = 4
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

if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-Status "$errorCount errors occurred. Check log: $errorLog" Warn
    } else {
        Remove-Item $errorLog -Force
    }
}

Complete-SubProgress -Activity "PowerCfg Registry"
Write-OverallProgress -Status "PowerCfg Registry complete" -SubPercent 100
Write-Step '[4/5] PowerCfg Registry' -Done

# =============================================================================
# STEP 5 - CPU OPTIMIZATION (AC / DC)
# =============================================================================
$script:CurrentStep = 5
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

if (Test-Path $errorLog) {
    $errorCount = (Get-Content $errorLog | Measure-Object -Line).Lines
    if ($errorCount -gt 0) {
        Write-Status "$errorCount errors occurred. Check log: $errorLog" Warn
    } else {
        Remove-Item $errorLog -Force
    }
}

Complete-SubProgress -Activity "CPU Optimization"
Write-OverallProgress -Status "CPU Optimization complete" -SubPercent 100
Write-Step '[5/5] CPU Optimization' -Done

# =============================================================================
# FINAL SUMMARY
# =============================================================================
Reset-AllProgress
Clear-Host
Write-Banner 'SIGMA PERFORMANCES - SUMMARY' -Subtitle 'All optimizations applied'
Write-Step '[1/5] Windows Defender (disable / restore)' -Done
Write-Step '[2/5] Device Cleanup' -Done
Write-Step '[3/5] Telemetry & Tracking Removal' -Done
Write-Step '[4/5] PowerCfg Registry' -Done
Write-Step '[5/5] CPU Optimization' -Done
Write-Host ''
Write-Status 'All optimizations applied.' Success
Write-Status 'System reboot required.' Warn
Write-Host ''
Write-Status 'I hope you created a restore point!' Info
Write-Status 'Have a good day!' Info
Write-Host ''

# =============================================================================
# REBOOT PROMPT
# =============================================================================
$rebootChoice = Read-Host "Press R to reboot now, or Q to quit"

if ($rebootChoice -eq "R" -or $rebootChoice -eq "r") {
    shutdown /r /f /t 0
} else {
    exit 0
}
