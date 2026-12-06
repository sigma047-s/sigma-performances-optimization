#Requires -RunAsAdministrator

# =============================================================================
# SIGMA PERFORMANCES - ALL-IN-ONE OPTIMIZATION SUITE
# Dashboard UI edition
# =============================================================================

$script:TotalSteps = 5
$script:CurrentStep = 0
$script:StepStart = Get-Date
$script:StepName = ""
$script:LastDraw = [datetime]::MinValue
$script:StepResults = [ordered]@{}
$script:GlobalStart = Get-Date

# =============================================================================
# CONSOLE CAPABILITY DETECTION
# =============================================================================
$script:SupportsCursor = $true
try {
    if ([Console]::IsOutputRedirected) { $script:SupportsCursor = $false }
    $null = [Console]::CursorTop
} catch { $script:SupportsCursor = $false }

# Fall back to ASCII if non-unicode output won't render box glyphs
$script:UseUnicode = $true
try {
    $test = [Console]::OutputEncoding.CodePage
    if ($test -ne 65001 -and $test -ne 1200) {
        # Try to set UTF-8; if it fails, fall back
        try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 }
        catch { $script:UseUnicode = $false }
    }
} catch { $script:UseUnicode = $false }

if ($script:UseUnicode) {
    $script:G = @{
        Full   = '█'; Empty = '░'; Tick = '✓'; Cross = '✗'
        Spinner = @('⠋','⠙','⠹','⠸','⠼','⠴','⠦','⠧','⠇','⠏')
        Divider = '─'
    }
} else {
    $script:G = @{
        Full   = '#'; Empty = '-'; Tick = '+'; Cross = 'x'
        Spinner = @('|','/','-','\')
        Divider = '-'
    }
}
$script:SpinIndex = 0

# =============================================================================
# DASHBOARD LAYOUT
# =============================================================================
$script:DashLines = 9
$script:DashTop = 0
$script:LogTop = 0
$script:LogY = 0

function Initialize-Dashboard {
    Clear-Host
    if (-not $script:SupportsCursor) { return }
    $script:DashTop = [Console]::CursorTop
    for ($i = 0; $i -lt $script:DashLines; $i++) { Write-Host "" }
    $script:LogTop = [Console]::CursorTop
    $script:LogY = $script:LogTop
}

function Get-Width {
    $w = 80
    try { $w = [Console]::WindowWidth } catch {}
    if ($w -lt 40) { $w = 40 }
    return $w
}

function Format-Dur {
    param([timespan]$t)
    if ($t.TotalMinutes -ge 1) { '{0}m {1:00}s' -f [int]$t.TotalMinutes, $t.Seconds }
    else                       { '{0:0.0}s' -f $t.TotalSeconds }
}

function Get-Eta {
    param([timespan]$Elapsed, [int]$Percent)
    if ($Percent -le 0) { return '--' }
    $total = $Elapsed.TotalSeconds / ($Percent / 100)
    $left = $total - $Elapsed.TotalSeconds
    if ($left -lt 1) { return 'now' }
    return Format-Dur ([timespan]::FromSeconds($left))
}

function Update-Dashboard {
    param(
        [int]$Percent     = 0,
        [string]$Current  = '',
        [string]$Phase    = 'Running'
    )
    if (-not $script:SupportsCursor) { return }

    $now = Get-Date
    if (($now - $script:LastDraw).TotalMilliseconds -lt 80) { return }
    $script:LastDraw = $now

    $elapsed = $now - $script:StepStart
    $overall = [math]::Round(
        ((($script:CurrentStep - 1) + ($Percent / 100)) / $script:TotalSteps) * 100
    )
    if ($overall -gt 100) { $overall = 100 }
    if ($overall -lt 0)   { $overall = 0 }

    $spin = $script:G.Spinner[$script:SpinIndex++ % $script:G.Spinner.Count]
    $eta  = Get-Eta -Elapsed $elapsed -Percent $overall
    $width = Get-Width
    $barW = [math]::Max(20, [math]::Min(40, $width - 30))
    $filled = [math]::Round($barW * $overall / 100)
    $bar = ($script:G.Full * $filled) + ($script:G.Empty * ($barW - $filled))

    $title = "  SIGMA PERFORMANCES"
    $line1 = ("  {0}  [{1}] {2,3}%" -f $spin, $bar, $overall)
    $line2 = ("     Step {0}/{1} · {2}" -f $script:CurrentStep, $script:TotalSteps, $script:StepName)
    $cur = if ($Current.Length -gt ($width - 12)) { $Current.Substring(0, $width - 15) + '...' } else { $Current }
    $line3 = "     $cur"
    $line4 = ("     {0} elapsed · ~{1} left" -f (Format-Dur $elapsed), $eta)
    $blank = ''

    $savedY = 0
    try { $savedY = [Console]::CursorTop } catch {}
    [Console]::SetCursorPosition(0, $script:DashTop)
    Write-Host ($title.PadRight($width)) -ForegroundColor DarkCyan
    Write-Host ($line1.PadRight($width)) -ForegroundColor Green
    Write-Host ($line2.PadRight($width)) -ForegroundColor Cyan
    Write-Host ($line3.PadRight($width)) -ForegroundColor Gray
    Write-Host ($line4.PadRight($width)) -ForegroundColor DarkGray
    for ($i = 5; $i -lt $script:DashLines; $i++) { Write-Host ($blank.PadRight($width)) }

    $target = [math]::Max($script:LogY, $script:LogTop)
    [Console]::SetCursorPosition(0, [math]::Min($target, [Console]::BufferHeight - 1))
    $script:LogY = [Console]::CursorTop
}

function Write-Log {
    param(
        [string]$Text = '',
        [ConsoleColor]$Color = 'Gray'
    )
    if (-not $script:SupportsCursor) {
        Write-Host $Text -ForegroundColor $Color
        return
    }
    # If we've scrolled past the log area, follow the bottom
    if ($script:LogY -lt $script:LogTop) { $script:LogY = $script:LogTop }
    [Console]::SetCursorPosition(0, $script:LogY)
    Write-Host ($Text.PadRight((Get-Width))) -ForegroundColor $Color
    $script:LogY = [Console]::CursorTop
}

function Write-Divider {
    param([string]$Label)
    $w = Get-Width
    $left = " $Label "
    $pad = [math]::Max(0, $w - $left.Length - 4)
    $half = [math]::Floor($pad / 2)
    $line = (' ' + ($script:G.Divider * $half)) + $left + ($script:G.Divider * ($pad - $half))
    Write-Log $line DarkCyan
}

function Write-Tick {
    param([string]$Label, [timespan]$T)
    if (-not $script:SupportsCursor) {
        Write-Host ("  [{0}] {1}  {2}" -f $script:G.Tick, $Label.PadRight(38), (Format-Dur $T)) -ForegroundColor Green
        return
    }
    $frames = @(
        "[   ]",
        "[.  ]",
        "[.. ]",
        "[...]",
        ("[{0}]" -f $script:G.Tick)
    )
    $w = Get-Width
    foreach ($f in $frames) {
        [Console]::SetCursorPosition(0, $script:LogY)
        $line = ("  {0} {1}  {2}" -f $f, $Label.PadRight(38), (Format-Dur $T))
        Write-Host ($line.PadRight($w)) -NoNewline -ForegroundColor Green
        Start-Sleep -Milliseconds 55
    }
    Write-Host ""
    $script:LogY = [Console]::CursorTop
}

function Read-Confirm {
    param(
        [string]$Prompt,
        [string]$Code = 'YES'
    )
    Write-Log ''
    Write-Log ("  {0}  [type '{1}']" -f $Prompt, $Code) Yellow
    $ans = Read-Host
    return ($ans -eq $Code)
}

# =============================================================================
# STEP WRAPPER
# =============================================================================
function Invoke-Step {
    param(
        [int]$Number,
        [string]$Name,
        [scriptblock]$Body
    )
    $script:CurrentStep = $Number
    $script:StepName = $Name
    $script:StepStart = Get-Date

    Write-Divider ("STEP {0}/{1} · {2}" -f $Number, $script:TotalSteps, $Name)
    Update-Dashboard -Percent 0 -Current "Starting..." -Phase 'Running'

    $result = & $Body

    $elapsed = (Get-Date) - $script:StepStart
    Update-Dashboard -Percent 100 -Current "Complete" -Phase 'Done'
    Write-Tick ("[{0}/{1}] {2}" -f $Number, $script:TotalSteps, $Name) $elapsed
    $script:StepResults[$Number] = [pscustomobject]@{
        Number  = $Number
        Name    = $Name
        Elapsed = $elapsed
        Details = $result
    }
}

# =============================================================================
# HELPERS - REGISTRY / SERVICES (unchanged behavior)
# =============================================================================
$script:errorLog = $null

function Set-ErrorLog {
    param([string]$Name)
    $script:errorLog = Join-Path $env:TEMP $Name
    if (Test-Path $script:errorLog) { Remove-Item $script:errorLog -Force }
}

function Write-ErrLog {
    param([string]$Text)
    if ($script:errorLog) { Add-Content -Path $script:errorLog -Value $Text -ErrorAction SilentlyContinue }
}

function Report-Errors {
    if (-not $script:errorLog) { return 0 }
    if (Test-Path $script:errorLog) {
        $count = (Get-Content $script:errorLog | Measure-Object -Line).Lines
        if ($count -gt 0) {
            Write-Log ("  ! {0} errors  ·  log: {1}" -f $count, $script:errorLog) Yellow
            return $count
        }
        Remove-Item $script:errorLog -Force -ErrorAction SilentlyContinue
    }
    return 0
}

function Remove-RegValue {
    param([string]$Path, [string]$Name)
    try {
        if (Test-Path $Path) {
            $prop = Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
            if ($null -ne $prop) {
                Remove-ItemProperty -Path $Path -Name $Name -Force -ErrorAction Stop
            }
        }
    } catch { Write-ErrLog "$Path\$Name : $($_.Exception.Message)" }
}

function Set-RegDword {
    param([string]$Path, [string]$Name, [int]$Value)
    try {
        if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType DWord -Force -ErrorAction Stop | Out-Null
    } catch { Write-ErrLog "$Path\$Name : $($_.Exception.Message)" }
}

function Set-RegistryValue {
    param([string]$Path, [string]$Name, $Value, [string]$Type)
    try {
        if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force -ErrorAction Stop | Out-Null
    } catch { Write-ErrLog $_.Exception.Message }
}

# =============================================================================
# DEFENDER FUNCTIONS
# =============================================================================
function Disable-DefenderProtection {
    $defenderPolicy = "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender"
    $rtpPolicy      = "$defenderPolicy\Real-Time Protection"
    $sigPolicy      = "$defenderPolicy\Signature Updates"
    $spynetPolicy   = "$defenderPolicy\Spynet"
    $featuresKey    = "HKLM:\SOFTWARE\Microsoft\Windows Defender\Features"

    Update-Dashboard -Percent 10 -Current "Writing Defender root policy DWORDs..."
    foreach ($v in @("DisableAntiSpyware","DisableRealtimeMonitoring","DisableAntiVirus",
                     "DisableSpecialRunningModes","DisableRoutinelyTackingAction","ServiceKeepAlive")) {
        Set-RegDword -Path $defenderPolicy -Name $v -Value 1
    }

    Update-Dashboard -Percent 25 -Current "Writing Real-Time Protection DWORDs..."
    if (-not (Test-Path $rtpPolicy)) { New-Item -Path $rtpPolicy -Force | Out-Null }
    foreach ($v in @("DisableBehaviorMonitoring","DisableOnAccesProtection",
                     "DisableRealtimeMonitoring","DisableScanOnRealtimeEnable")) {
        Set-RegDword -Path $rtpPolicy -Name $v -Value 1
    }

    Update-Dashboard -Percent 35 -Current "Writing Signature Updates..."
    if (-not (Test-Path $sigPolicy)) { New-Item -Path $sigPolicy -Force | Out-Null }
    Set-RegDword -Path $sigPolicy -Name "ForceUpdateFromMU" -Value 1

    Update-Dashboard -Percent 45 -Current "Writing Spynet DWORD..."
    if (-not (Test-Path $spynetPolicy)) { New-Item -Path $spynetPolicy -Force | Out-Null }
    Set-RegDword -Path $spynetPolicy -Name "DisableBlockAtFirstSeen" -Value 1

    Update-Dashboard -Percent 60 -Current "Attempting to disable Tamper Protection..."
    try {
        if (-not (Test-Path $featuresKey)) { New-Item -Path $featuresKey -Force | Out-Null }
        New-ItemProperty -Path $featuresKey -Name "TamperProtection" -Value 4 -PropertyType DWord -Force -ErrorAction Stop | Out-Null
        Set-RegDword -Path $defenderPolicy -Name "DisableTamperProtection" -Value 1
    } catch { Write-ErrLog "TamperProtection(disable) : $($_.Exception.Message)" }

    Update-Dashboard -Percent 75 -Current "Stopping/disabling Defender services..."
    $services = @("WinDefend","WdNisSvc","Sense","SecurityHealthService","wscsvc")
    $i = 0
    foreach ($name in $services) {
        $i++
        Update-Dashboard -Percent (75 + [int](20 * $i / $services.Count)) -Current "Service: $name"
        try {
            Stop-Service -Name $name -Force -ErrorAction SilentlyContinue 2>> $script:errorLog
            Set-Service  -Name $name -StartupType Disabled -ErrorAction Stop 2>> $script:errorLog
        } catch { Write-ErrLog "$name : $($_.Exception.Message)" }
    }
    return @{ Mode = 'DISABLED'; Services = $services.Count }
}

function Restore-DefenderProtection {
    $defenderPolicy = "HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender"
    $rtpPolicy      = "$defenderPolicy\Real-Time Protection"
    $sigPolicy      = "$defenderPolicy\Signature Updates"
    $spynetPolicy   = "$defenderPolicy\Spynet"
    $featuresKey    = "HKLM:\SOFTWARE\Microsoft\Windows Defender\Features"

    Update-Dashboard -Percent 10 -Current "Deleting Defender root DWORDs..."
    foreach ($v in @("DisableAntiSpyware","DisableRealtimeMonitoring","DisableAntiVirus",
                     "DisableSpecialRunningModes","DisableRoutinelyTackingAction",
                     "ServiceKeepAlive","DisableTamperProtection")) {
        Remove-RegValue -Path $defenderPolicy -Name $v
    }
    Update-Dashboard -Percent 40 -Current "Deleting Real-Time Protection DWORDs..."
    foreach ($v in @("DisableBehaviorMonitoring","DisableOnAccesProtection",
                     "DisableRealtimeMonitoring","DisableScanOnRealtimeEnable")) {
        Remove-RegValue -Path $rtpPolicy -Name $v
    }
    Update-Dashboard -Percent 60 -Current "Deleting Signature Updates DWORD..."
    Remove-RegValue -Path $sigPolicy -Name "ForceUpdateFromMU"
    Update-Dashboard -Percent 75 -Current "Deleting Spynet DWORD..."
    Remove-RegValue -Path $spynetPolicy -Name "DisableBlockAtFirstSeen"
    Update-Dashboard -Percent 90 -Current "Deleting TamperProtection DWORD..."
    Remove-RegValue -Path $featuresKey -Name "TamperProtection"
    return @{ Mode = 'RESTORED' }
}

# =============================================================================
# BOOT DASHBOARD
# =============================================================================
Initialize-Dashboard

Write-Log ""
Write-Log "  ================================================================" DarkCyan
Write-Log "    S I G M A   P E R F O R M A N C E S" Green
Write-Log "  ================================================================" DarkCyan
Write-Log ""
Write-Log "  This will apply, in order:" Yellow
Write-Log "    1) Windows Defender    disable OR restore (you choose next)" Yellow
Write-Log "    2) Device Cleanup      unknown + ghost devices" Yellow
Write-Log "    3) Telemetry Removal   services, tasks, keys, WER" Yellow
Write-Log "    4) PowerCfg Registry   policy values" Yellow
Write-Log "    5) CPU Optimization    AC + DC processor settings" Yellow
Write-Log ""
Write-Log "  Make sure you have a System Restore point." Red
Write-Log ""

$go = Read-Confirm -Prompt "Proceed with ALL optimizations?" -Code 'Y'
if (-not $go) {
    Write-Log ""
    Write-Log "  Exiting. No changes made." Cyan
    Start-Sleep -Milliseconds 800
    exit 0
}

Write-Log ""
Write-Log "  Starting in 2 seconds... press Ctrl+C to abort." DarkGray
Start-Sleep -Seconds 2

# =============================================================================
# STEP 1 - WINDOWS DEFENDER (menu)
# =============================================================================
$script:CurrentStep = 1
$script:StepStart = Get-Date
$script:StepName = 'Windows Defender'
Write-Divider "STEP 1/5 · WINDOWS DEFENDER"
Update-Dashboard -Percent 0 -Current "Awaiting choice..."

Write-Log ""
Write-Log "  Choose what to do with Windows Defender:" Yellow
Write-Log "    1) DISABLE   write policy DWORDs and stop Defender services" White
Write-Log "    2) RESTORE   remove the DWORDs written by this script" White
Write-Log "    3) SKIP      leave Defender untouched" White
Write-Log "  Tip: use RESTORE only after a previous DISABLE." DarkGray
Write-Log ""
$defChoice = Read-Host "  Enter 1, 2 or 3"

Set-ErrorLog 'sigma_defender_errors.log'
$defResult = $null

switch ($defChoice) {
    "1" {
        if (Read-Confirm -Prompt "Type YES to confirm DISABLE Defender" -Code 'YES') {
            $defResult = Disable-DefenderProtection
        } else {
            Write-Log "  Defender disable skipped (no confirmation)." Yellow
            $defResult = @{ Mode = 'SKIPPED' }
        }
    }
    "2" {
        $defResult = Restore-DefenderProtection
    }
    "3" {
        Write-Log "  Defender step skipped." Yellow
        $defResult = @{ Mode = 'SKIPPED' }
    }
    default {
        Write-Log "  Invalid choice. Defender step skipped." Yellow
        $defResult = @{ Mode = 'SKIPPED' }
    }
}

$null = Report-Errors
$elapsed = (Get-Date) - $script:StepStart
Write-Tick ("[1/5] Windows Defender ({0})" -f $defResult.Mode) $elapsed
$script:StepResults[1] = [pscustomobject]@{ Number=1; Name='Windows Defender'; Elapsed=$elapsed; Details=$defResult }

# =============================================================================
# STEP 2 - DEVICE CLEANUP
# =============================================================================
Invoke-Step 2 'Device Cleanup' {
    Set-ErrorLog 'sigma_device_cleanup_errors.log'
    $removedUnknown = 0
    $removedGhost = 0

    Update-Dashboard -Percent 5 -Current "Scanning for unknown devices..."
    $unknown = @(Get-PnpDevice | Where-Object { $_.Status -eq 'Unknown' })
    if ($unknown.Count -eq 0) {
        Update-Dashboard -Percent 25 -Current "No unknown devices."
    } else {
        $i = 0
        foreach ($d in $unknown) {
            $i++
            Update-Dashboard -Percent (5 + [int](20 * $i / $unknown.Count)) -Current ("Removing unknown: {0}" -f $d.FriendlyName)
            pnputil /remove-device $d.InstanceId 2>> $script:errorLog | Out-Null
            $removedUnknown++
        }
    }

    Update-Dashboard -Percent 30 -Current "Scanning for ghost devices..."
    $ghost = @(Get-PnpDevice | Where-Object { $_.Present -eq $false })
    if ($ghost.Count -eq 0) {
        Update-Dashboard -Percent 75 -Current "No ghost devices."
    } else {
        Write-Log ""
        Write-Log "  Ghost devices found:" Cyan
        foreach ($d in $ghost) { Write-Log ("    - {0}  (Status: {1})" -f $d.FriendlyName, $d.Status) DarkGray }
        Write-Log ""
        Write-Log "  Removing ghost devices can break old configurations." Red
        if (Read-Confirm -Prompt "Proceed with ghost device removal?" -Code 'YES') {
            $i = 0
            foreach ($d in $ghost) {
                $i++
                Update-Dashboard -Percent (30 + [int](45 * $i / $ghost.Count)) -Current ("Removing ghost: {0}" -f $d.FriendlyName)
                pnputil /remove-device $d.InstanceId 2>> $script:errorLog | Out-Null
                $removedGhost++
            }
        } else {
            Write-Log "  Ghost device removal skipped." Yellow
        }
    }

    Update-Dashboard -Percent 95 -Current "Rescanning hardware..."
    pnputil /scan-devices 2>> $script:errorLog | Out-Null
    $null = Report-Errors

    return @{ Unknown = $removedUnknown; Ghost = $removedGhost }
}

# =============================================================================
# STEP 3 - TELEMETRY REMOVAL
# =============================================================================
Invoke-Step 3 'Telemetry & Tracking Removal' {
    Set-ErrorLog 'sigma_privacy_errors.log'

    Update-Dashboard -Percent 5 -Current "Writing Telemetry registry keys..."
    foreach ($p in @(
        "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection",
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection",
        "HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Policies\DataCollection")) {
        New-Item -Path $p -Force -ErrorAction SilentlyContinue | Out-Null
        New-ItemProperty -Path $p -Name "AllowTelemetry" -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
    }
    New-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" -Name "Enabled" -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
    New-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\PolicyManager\default\WiFi\AllowWiFiHotSpotReporting" -Name "value" -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
    New-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\WcmSvc\wifinetworkmanager\config" -Name "AutoConnectAllowedOEM" -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
    New-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy" -Name "TailoredExperiencesWithDiagnosticDataEnabled" -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null

    Update-Dashboard -Percent 30 -Current "Disabling telemetry services..."
    foreach ($s in @("DiagTrack","dmwappushservice")) {
        Stop-Service $s -ErrorAction SilentlyContinue 2>> $script:errorLog
        Set-Service  $s -StartupType Disabled -ErrorAction SilentlyContinue 2>> $script:errorLog
    }

    Update-Dashboard -Percent 50 -Current "Disabling telemetry scheduled tasks..."
    $tasks = @(
        "\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser",
        "\Microsoft\Windows\Application Experience\ProgramDataUpdater",
        "\Microsoft\Windows\Application Experience\StartupAppTask",
        "\Microsoft\Windows\Customer Experience Improvement Program\Consolidator",
        "\Microsoft\Windows\Customer Experience Improvement Program\BthSQM",
        "\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip",
        "\Microsoft\Windows\Windows Error Reporting\QueueReporting")
    foreach ($t in $tasks) {
        Disable-ScheduledTask -TaskPath (Split-Path $t -Parent) -TaskName (Split-Path $t -Leaf) -ErrorAction SilentlyContinue 2>> $script:errorLog
    }

    Update-Dashboard -Percent 70 -Current "Disabling background apps (global)..."
    New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" -Force -ErrorAction SilentlyContinue | Out-Null
    New-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy" -Name "LetAppsRunInBackground" -Value 2 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null

    Update-Dashboard -Percent 85 -Current "Disabling Windows Error Reporting..."
    New-Item -Path "HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting" -Force -ErrorAction SilentlyContinue | Out-Null
    New-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting" -Name "Disabled" -Value 1 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
    Set-Service  "WerSvc" -StartupType Disabled -ErrorAction SilentlyContinue 2>> $script:errorLog
    Stop-Service "WerSvc" -ErrorAction SilentlyContinue 2>> $script:errorLog

    Update-Dashboard -Percent 95 -Current "Disabling Task Scheduler history logging..."
    wevtutil set-log "Microsoft-Windows-TaskScheduler/Operational" /enabled:false 2>> $script:errorLog

    $null = Report-Errors
    return @{ Services = 2; Tasks = $tasks.Count }
}

# =============================================================================
# STEP 4 - POWERCfg REGISTRY
# =============================================================================
Invoke-Step 4 'PowerCfg Registry' {
    Set-ErrorLog 'sigma_powercfg_registry_errors.log'

    $regPath    = 'HKCU:\Control Panel\PowerCfg'
    $globalPath = 'HKCU:\Control Panel\PowerCfg\GlobalPowerPolicy'

    $policiesHex = @'
01,00,00,00,02,00,00,00,01,00,00,00,00,00,00,00,02,00,00,00,00,
00,00,00,00,00,00,00,00,00,00,00,2c,01,00,00,32,32,03,03,04,00,00,00,04,00,
00,00,00,00,00,00,00,00,00,00,84,03,00,00,2c,01,00,00,00,00,00,00,84,03,00,
00,00,01,64,64,64,64,00,00
'@
    $policiesBytes = [byte[]](
        $policiesHex -split ',' | ForEach-Object { [Convert]::ToByte($_.Trim(), 16) }
    )
    if ($policiesBytes.Count -ne 80) {
        Write-ErrLog "Policies hex parsed to $($policiesBytes.Count) bytes; expected 80."
    }

    Update-Dashboard -Percent 30 -Current "Writing CurrentPowerPolicy='4'..."
    Set-RegistryValue -Path $regPath -Name 'CurrentPowerPolicy' -Value '4' -Type String

    Update-Dashboard -Percent 70 -Current "Writing GlobalPowerPolicy hex..."
    Set-RegistryValue -Path $globalPath -Name 'Policies' -Value $policiesBytes -Type Binary

    $null = Report-Errors
    return @{}
}

# =============================================================================
# STEP 5 - CPU OPTIMIZATION
# =============================================================================
Invoke-Step 5 'CPU Optimization' {
    Set-ErrorLog 'sigma_optimization_errors.log'

    Update-Dashboard -Percent 3 -Current "Activating Ultimate Performance scheme..."
    powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 2>> $script:errorLog | Out-Null
    powercfg -setactive       e9a42b02-d5df-448d-aa00-03f14749eb61 2>> $script:errorLog | Out-Null

    $cpuSettings = [ordered]@{
        "PROCTHROTTLEMIN"=100; "PROCTHROTTLEMAX"=100; "PERFBOOSTMODE"=5
        "CPMINCORES"=100; "PERFINCTHRESHOLD"=1; "PERFDECREASETHRESHOLD"=100
        "PERFINCREASEPOLICY"=3; "PERFDECREASEPOLICY"=0; "RESPONSIVENESS"=100
        "PERFORMANCECORES"=0; "PERFEPP"=0; "IDLEDEMOTE"=0; "IDLEPROMOTE"=100
        "PERFBOOSTPOL"=100; "SHORTTHREADBOOST"=3; "HETEROPOLICY"=0
        "PERFINCRES"=0; "PERFDECRES"=0; "RESPENABLETHRESHOLD"=100
        "RESPPERFFLOOR"=100; "IDLESTATE"=0; "PERFAUTONOMOUS"=0
        "PERFAUTONOMOUSACTIVEWINDOW"=100; "CPMAXCORES"=100; "CPEPP"=0
        "CPPARKING"=0; "CPPARKED"=0; "CPCONCURRENCY"=100; "CPHEADROOM"=100
        "CPLATENCY"=100; "CPLOAD"=100; "CPREQUESTS"=100; "CPRANDOM"=0
        "MAXFREQ"=0; "MINFREQ"=0; "SCHEDPOLICY"=2; "SHORTTHREADSCHED"=2
        "STARTPOLICY"=0; "STOPPOLICY"=0; "HETEROEPP"=0
        "HETEROPROCESSPOLICY"=0; "HETEROTHREADPOLICY"=0
        "PERFDUTYCYCLING"=100; "PERFDPC"=1; "PERFEPPBOOST"=100
        "PERFEPPBACKOFF"=100; "PERFHISTORY"=0; "PERFCHECK"=0
        "PERFLATENCY"=100; "PERFAUTONOMOUSFREQUENCY"=0
    }
    $keys = @($cpuSettings.Keys)
    $total = $keys.Count
    $idx = 0
    foreach ($k in $keys) {
        $idx++
        Update-Dashboard -Percent (5 + [int](93 * $idx / $total)) -Current ("Applying: {0} ({1}/{2})" -f $k, $idx, $total)
        powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR $k $cpuSettings[$k] 2>> $script:errorLog | Out-Null
        powercfg /setdcvalueindex SCHEME_CURRENT SUB_PROCESSOR $k $cpuSettings[$k] 2>> $script:errorLog | Out-Null
    }

    Update-Dashboard -Percent 98 -Current "Applying extra processor GUID..."
    powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR 94d3a615-a899-4ac5-ae2b-e4d8f634367f 1 2>> $script:errorLog | Out-Null
    powercfg /setdcvalueindex SCHEME_CURRENT SUB_PROCESSOR 94d3a615-a899-4ac5-ae2b-e4d8f634367f 1 2>> $script:errorLog | Out-Null

    Update-Dashboard -Percent 99 -Current "Committing power scheme..."
    powercfg -setactive SCHEME_CURRENT 2>> $script:errorLog | Out-Null

    $null = Report-Errors
    return @{ Settings = $total }
}

# =============================================================================
# SUMMARY
# =============================================================================
Write-Log ""
Write-Log "  ================================================================" DarkCyan
Write-Log "    SIGMA PERFORMANCES · COMPLETE" Green
Write-Log
