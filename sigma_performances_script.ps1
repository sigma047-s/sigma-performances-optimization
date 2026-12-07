#Requires -RunAsAdministrator

# =============================================================================
# SIGMA PERFORMANCES - ENGINEERED PROGRESS EDITION
# =============================================================================

$ErrorActionPreference = 'Continue'
$ProgressPreference    = 'SilentlyContinue'   # kill PowerShell's own progress bar

# ---------------------------------------------------------------------------
# CONSOLE CAPABILITY
# ---------------------------------------------------------------------------
$script:Interactive = $true
try {
    if ([Console]::IsOutputRedirected) { $script:Interactive = $false }
    $null = [Console]::CursorTop
} catch { $script:Interactive = $false }

$script:Unicode = $true
try {
    $cp = [Console]::OutputEncoding.CodePage
    if ($cp -ne 65001 -and $cp -ne 1200) {
        try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 }
        catch { $script:Unicode = $false }
    }
} catch { $script:Unicode = $false }

if ($script:Unicode) {
    $G = @{
        FillLead  = '█'
        Fill      = '▓'
        FillSoft  = '▒'
        Empty     = '░'
        Spinner   = @('⠋','⠙','⠹','⠸','⠼','⠴','⠦','⠧','⠇','⠏')
        Tick      = '✔'
        Cross     = '✖'
        Line      = '─'
        ThickLine = '━'
        Dot       = '·'
        Arrow     = '›'
        BarL      = '['
        BarR      = ']'
    }
} else {
    $G = @{
        FillLead  = '#'
        Fill      = '#'
        FillSoft  = '+'
        Empty     = '-'
        Spinner   = @('|','/','-','\')
        Tick      = '+'
        Cross     = 'x'
        Line      = '-'
        ThickLine = '='
        Dot       = '.'
        Arrow     = '>'
        BarL      = '['
        BarR      = ']'
    }
}

# ---------------------------------------------------------------------------
# GLOBAL STATE
# ---------------------------------------------------------------------------
$script:Steps       = @()
$script:StepIndex   = 0
$script:TotalSteps  = 0
$script:StepStart   = Get-Date
$script:GlobalStart = Get-Date
$script:SubPercent  = 0
$script:SubStatus   = ''
$script:SubCount    = 0
$script:SubTotal    = 0
$script:SpinIdx     = 0
$script:LastDraw    = [datetime]::MinValue
$script:LogY        = 0
$script:LayoutTop   = 0
$script:LayoutLines = 0
$script:ErrorLog    = $null

# ---------------------------------------------------------------------------
# LOW-LEVEL HELPERS
# ---------------------------------------------------------------------------
function Get-TermWidth {
    $w = 80
    try { $w = [Console]::WindowWidth } catch {}
    if ($w -lt 50)  { $w = 50 }
    if ($w -gt 200) { $w = 200 }
    return $w
}

function Format-Duration {
    param([timespan]$T)
    if ($T.TotalHours   -ge 1) { '{0}h {1:00}m {2:00}s' -f [int]$T.TotalHours, $T.Minutes, $T.Seconds }
    elseif ($T.TotalMinutes -ge 1) { '{0}m {1:00}s'     -f [int]$T.TotalMinutes, $T.Seconds }
    else                       { '{0:0.0}s'             -f $T.TotalSeconds }
}

function Format-Rate {
    param([double]$PerSec)
    if ($PerSec -le 0)    { return '--' }
    if ($PerSec -ge 10)   { return ('{0:0}'   -f $PerSec) }
    if ($PerSec -ge 1)    { return ('{0:0.0}' -f $PerSec) }
    return ('{0:0.00}' -f $PerSec)
}

# ---------------------------------------------------------------------------
# BAR RENDERERS
# ---------------------------------------------------------------------------
function New-ProgressBar {
    param(
        [int]$Width,
        [int]$Percent
    )
    if ($Percent -gt 100) { $Percent = 100 }
    if ($Percent -lt 0)   { $Percent = 0 }

    $inner = $Width - 2 - 2       # [ ... ] plus 1 pad each side
    if ($inner -lt 10) { $inner = 10 }

    $filled = [math]::Round($inner * $Percent / 100.0)
    if ($filled -gt $inner) { $filled = $inner }

    # Gradient fill: last filled char = lead, up to 3 before = fade
    $fill = ''
    for ($i = 0; $i -lt $filled; $i++) {
        $dist = $filled - 1 - $i
        if ($dist -eq 0)     { $fill += $G.FillLead }
        elseif ($dist -le 2) { $fill += $G.Fill }
        elseif ($dist -le 5) { $fill += $G.FillSoft }
        else                 { $fill += $G.Fill }
    }
    $empty = $G.Empty * ($inner - $filled)

    return @{
        Text  = ('{0} {1}{2} {3}' -f $G.BarL, $fill, $empty, $G.BarR)
        Inner = $inner
        Filled = $filled
    }
}

function New-Spinner {
    $s = $G.Spinner[$script:SpinIdx++ % $G.Spinner.Count]
    return $s
}

# ---------------------------------------------------------------------------
# LAYOUT
# ---------------------------------------------------------------------------
function Initialize-Layout {
    if (-not $script:Interactive) { return }
    Clear-Host
    $script:LayoutTop = [Console]::CursorTop
    # Reserve the pinned header block (built dynamically below)
    $script:LayoutLines = 0
    $script:LogY = [Console]::CursorTop
}

function Get-HeaderLines {
    $width = Get-TermWidth
    $barW  = [math]::Max(20, $width - 6)
    $overall = 0
    if ($script:TotalSteps -gt 0) {
        $base = [math]::Max(0, $script:StepIndex - 1)
        $overall = [math]::Round((($base + ($script:SubPercent / 100.0)) / $script:TotalSteps) * 100)
    }
    $overall = [math]::Max(0, [math]::Min(100, $overall))

    $bar     = New-ProgressBar -Width $barW -Percent $overall
    $spinner = New-Spinner
    $elapsed = (Get-Date) - $script:GlobalStart

    # ETA from global progress
    $eta = '--'
    if ($overall -gt 0) {
        $totalSec = $elapsed.TotalSeconds / ($overall / 100.0)
        $left     = $totalSec - $elapsed.TotalSeconds
        if ($left -le 1) { $eta = 'now' } else { $eta = Format-Duration ([timespan]::FromSeconds($left)) }
    }

    # Rate (items per second over current step)
    $rate = '--'
    if ($script:SubTotal -gt 0) {
        $stepEl = ((Get-Date) - $script:StepStart).TotalSeconds
        if ($stepEl -gt 0.5) { $rate = Format-Rate ($script:SubCount / $stepEl) }
    }

    $stepName = ''
    if ($script:StepIndex -ge 1 -and $script:StepIndex -le $script:Steps.Count) {
        $stepName = $script:Steps[$script:StepIndex - 1].Name
    }

    $lines = @()
    $lines += ('  SIGMA PERFORMANCES  ' + $G.Dot + '  Optimizing system')
    $lines += ('  ' + $bar.Text + ('  {0,3}%' -f $overall))
    $lines += ('  {0}  Step {1}/{2}: {3}' -f $spinner, $script:StepIndex, $script:TotalSteps, $stepName)
    $sub = $script:SubStatus
    if ($sub.Length -gt ($width - 8)) { $sub = $sub.Substring(0, $width - 11) + '...' }
    $lines += ('    ' + $G.Arrow + ' ' + $sub)
    $lines += ('  ' + ('{0} elapsed  {1} ETA  {2} items/s' -f (Format-Duration $elapsed), $eta, $rate))
    $lines += ('  ' + ($G.Line * ($width - 4)))

    return $lines
}

function Get-ChecklistLines {
    $width = Get-TermWidth
    $lines = @()
    foreach ($step in $script:Steps) {
        switch ($step.State) {
            'done' {
                $time = Format-Duration $step.Elapsed
                $lines += ('  [{0}] {1}/{2}  {3}  {4}' -f $G.Tick, $step.Number, $script:TotalSteps, $step.Name.PadRight(38).Substring(0,38), $time.PadLeft(8))
            }
            'active' {
                $lines += ('  [{0}] {1}/{2}  {3}  running...' -f $G.Spinner[0], $step.Number, $script:TotalSteps, $step.Name.PadRight(38).Substring(0,38))
            }
            default {
                $lines += ('  [ ] {0}/{1}  {2}  pending' -f $step.Number, $script:TotalSteps, $step.Name.PadRight(38).Substring(0,38))
            }
        }
    }
    return $lines
}

# ---------------------------------------------------------------------------
# RENDER
# ---------------------------------------------------------------------------
function Render-Frame {
    if (-not $script:Interactive) { return }

    $now = Get-Date
    if (($now - $script:LastDraw).TotalMilliseconds -lt 110) { return }
    $script:LastDraw = $now

    $width = Get-TermWidth
    $header = Get-HeaderLines
    $check  = Get-ChecklistLines

    $block = @()
    $block += $header
    $block += ''
    $block += '  CHECKLIST'
    $block += $check
    $block += ''

    # Pad every line to width to erase remnants
    $padded = foreach ($l in $block) {
        if ($l.Length -lt $width) { $l + (' ' * ($width - $l.Length)) } else { $l.Substring(0, $width) }
    }

    $savedY = 0
    try { $savedY = [Console]::CursorTop } catch {}

    [Console]::SetCursorPosition(0, $script:LayoutTop)
    $y = $script:LayoutTop
    foreach ($line in $padded) {
        if ($y -ge [Console]::BufferHeight) { break }
        [Console]::SetCursorPosition(0, $y)
        # Colorise the bar line specially
        Write-Host $line -NoNewline -ForegroundColor Gray
        $y++
    }
    $script:LayoutLines = $y - $script:LayoutTop

    $logTarget = [math]::Max($script:LayoutTop + $script:LayoutLines + 1, $script:LogY)
    if ($logTarget -ge [Console]::BufferHeight) { $logTarget = [Console]::BufferHeight - 1 }
    [Console]::SetCursorPosition(0, $logTarget)
    $script:LogY = [Console]::CursorTop
}

function Write-Log {
    param(
        [string]$Text = '',
        [ConsoleColor]$Color = 'Gray'
    )
    if (-not $script:Interactive) {
        Write-Host $Text -ForegroundColor $Color
        return
    }
    $width = Get-TermWidth
    $y = [math]::Max($script:LogY, $script:LayoutTop + $script:LayoutLines + 1)
    if ($y -ge [Console]::BufferHeight) { $y = [Console]::BufferHeight - 1 }
    [Console]::SetCursorPosition(0, $y)
    $line = if ($Text.Length -lt $width) { $Text + (' ' * ($width - $Text.Length)) } else { $Text.Substring(0, $width) }
    Write-Host $line -ForegroundColor $Color
    $script:LogY = [Console]::CursorTop
}

# ---------------------------------------------------------------------------
# STEP API
# ---------------------------------------------------------------------------
function Register-Step {
    param([string]$Name)
    $script:Steps += [pscustomobject]@{
        Number  = $script:Steps.Count + 1
        Name    = $Name
        State   = 'pending'
        Elapsed = [timespan]::Zero
    }
    $script:TotalSteps = $script:Steps.Count
}

function Start-Step {
    param([int]$Number)
    $script:StepIndex = $Number
    $script:StepStart = Get-Date
    $script:SubPercent = 0
    $script:SubStatus  = 'Starting...'
    $script:SubCount   = 0
    $script:SubTotal   = 0
    $script:Steps[$Number - 1].State = 'active'
    Render-Frame
}

function Update-Progress {
    param(
        [int]$Percent = -1,
        [string]$Status,
        [int]$Count,
        [int]$Total
    )
    if ($Percent -ge 0) { $script:SubPercent = [math]::Min(100, [math]::Max(0, $Percent)) }
    if ($PSBoundParameters.ContainsKey('Status')) { $script:SubStatus = $Status }
    if ($PSBoundParameters.ContainsKey('Count'))  { $script:SubCount = $Count }
    if ($PSBoundParameters.ContainsKey('Total'))  { $script:SubTotal = $Total }
    Render-Frame
}

function Complete-Step {
    $idx = $script:StepIndex - 1
    if ($idx -ge 0 -and $idx -lt $script:Steps.Count) {
        $script:Steps[$idx].State   = 'done'
        $script:Steps[$idx].Elapsed = (Get-Date) - $script:StepStart
    }
    $script:SubPercent = 100
    $script:SubStatus  = 'Complete'
    Render-Frame
    Write-Log ('  {0} {1}/{2} {3} finished in {4}' -f $G.Tick, $script:StepIndex, $script:TotalSteps,
               $script:Steps[$idx].Name, (Format-Duration $script:Steps[$idx].Elapsed)) Green
}

# ---------------------------------------------------------------------------
# ERROR LOGGING
# ---------------------------------------------------------------------------
function Set-ErrorLog {
    param([string]$Name)
    $script:ErrorLog = Join-Path $env:TEMP $Name
    if (Test-Path $script:ErrorLog) { Remove-Item $script:ErrorLog -Force -ErrorAction SilentlyContinue }
}

function Write-ErrLog {
    param([string]$Text)
    if ($script:ErrorLog) { Add-Content -Path $script:ErrorLog -Value $Text -ErrorAction SilentlyContinue }
}

function Report-Errors {
    if (-not $script:ErrorLog -or -not (Test-Path $script:ErrorLog)) { return 0 }
    $count = (Get-Content $script:ErrorLog | Measure-Object -Line).Lines
    if ($count -gt 0) {
        Write-Log ('  {0} {1} errors  {2} log: {3}' -f $G.Cross, $count, $G.Dot, $script:ErrorLog) Yellow
        return $count
    }
    Remove-Item $script:ErrorLog -Force -ErrorAction SilentlyContinue
    return 0
}

function Read-Confirm {
    param([string]$Prompt, [string]$Code = 'YES')
    Write-Log ''
    Write-Log ('  {0}  [{1}] ' -f $Prompt, $Code) Yellow
    $ans = Read-Host
    return ($ans -eq $Code)
}

# ---------------------------------------------------------------------------
# REGISTRY / SERVICE HELPERS (identical behavior)
# ---------------------------------------------------------------------------
function Remove-RegValue {
    param([string]$Path, [string]$Name)
    try {
        if (Test-Path $Path) {
            $prop = Get-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
            if ($null -ne $prop) { Remove-ItemProperty -Path $Path -Name $Name -Force -ErrorAction Stop }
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

function Set-RegValue {
    param([string]$Path, [string]$Name, $Value, [string]$Type)
    try {
        if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
        New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force -ErrorAction Stop | Out-Null
    } catch { Write-ErrLog $_.Exception.Message }
}

# =============================================================================
# BOOT
# =============================================================================
Initialize-Layout

Write-Log ''
Write-Log ('  ' + ($G.ThickLine * (Get-TermWidth - 4))) DarkCyan
Write-Log '    S I G M A   P E R F O R M A N C E S' Green
Write-Log ('  ' + ($G.ThickLine * (Get-TermWidth - 4))) DarkCyan
Write-Log ''
Write-Log '  Applied optimizations, in order:' Yellow
Write-Log '    1) Windows Defender    disable OR restore (you choose)' Yellow
Write-Log '    2) Device Cleanup      unknown + ghost devices' Yellow
Write-Log '    3) Telemetry Removal   services, tasks, keys, WER' Yellow
Write-Log '    4) PowerCfg Registry   policy values' Yellow
Write-Log '    5) CPU Optimization    AC + DC processor settings' Yellow
Write-Log ''
Write-Log '  Make sure you have a System Restore point.' Red
Write-Log ''

if (-not (Read-Confirm -Prompt 'Proceed with ALL optimizations?' -Code 'Y')) {
    Write-Log ''
    Write-Log '  Exiting. No changes made.' Cyan
    Start-Sleep -Milliseconds 700
    exit 0
}

Write-Log ''
Write-Log '  Starting in 2 seconds  (Ctrl+C to abort)' DarkGray
Start-Sleep -Seconds 2

# =============================================================================
# REGISTER STEPS
# =============================================================================
Register-Step 'Windows Defender'
Register-Step 'Device Cleanup'
Register-Step 'Telemetry Removal'
Register-Step 'PowerCfg Registry'
Register-Step 'CPU Optimization'

# =============================================================================
# STEP 1 - DEFENDER (menu)
# =============================================================================
Start-Step 1
Update-Progress -Percent 0 -Status 'Awaiting choice...' -Count 0 -Total 1

Write-Log ''
Write-Log '  STEP 1 - WINDOWS DEFENDER' Cyan
Write-Log '    1) DISABLE   write policy DWORDs and stop Defender services' White
Write-Log '    2) RESTORE   remove the DWORDs written by this script' White
Write-Log '    3) SKIP      leave Defender untouched' White
Write-Log ''
$defChoice = Read-Host '  Enter 1, 2 or 3'

Set-ErrorLog 'sigma_defender_errors.log'
$defMode = 'SKIPPED'

switch ($defChoice) {
    '1' {
        if (Read-Confirm -Prompt 'Type YES to confirm DISABLE Defender' -Code 'YES') {
            $defenderPolicy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender'
            $rtpPolicy      = "$defenderPolicy\Real-Time Protection"
            $sigPolicy      = "$defenderPolicy\Signature Updates"
            $spynetPolicy   = "$defenderPolicy\Spynet"
            $featuresKey    = 'HKLM:\SOFTWARE\Microsoft\Windows Defender\Features'

            Update-Progress -Percent 10 -Status 'Writing Defender root DWORDs...'
            foreach ($v in @('DisableAntiSpyware','DisableRealtimeMonitoring','DisableAntiVirus',
                             'DisableSpecialRunningModes','DisableRoutinelyTackingAction','ServiceKeepAlive')) {
                Set-RegDword -Path $defenderPolicy -Name $v -Value 1
            }

            Update-Progress -Percent 25 -Status 'Writing Real-Time Protection DWORDs...'
            if (-not (Test-Path $rtpPolicy)) { New-Item -Path $rtpPolicy -Force | Out-Null }
            foreach ($v in @('DisableBehaviorMonitoring','DisableOnAccesProtection',
                             'DisableRealtimeMonitoring','DisableScanOnRealtimeEnable')) {
                Set-RegDword -Path $rtpPolicy -Name $v -Value 1
            }

            Update-Progress -Percent 35 -Status 'Writing Signature Updates...'
            if (-not (Test-Path $sigPolicy)) { New-Item -Path $sigPolicy -Force | Out-Null }
            Set-RegDword -Path $sigPolicy -Name 'ForceUpdateFromMU' -Value 1

            Update-Progress -Percent 45 -Status 'Writing Spynet DWORD...'
            if (-not (Test-Path $spynetPolicy)) { New-Item -Path $spynetPolicy -Force | Out-Null }
            Set-RegDword -Path $spynetPolicy -Name 'DisableBlockAtFirstSeen' -Value 1

            Update-Progress -Percent 60 -Status 'Disabling Tamper Protection...'
            try {
                if (-not (Test-Path $featuresKey)) { New-Item -Path $featuresKey -Force | Out-Null }
                New-ItemProperty -Path $featuresKey -Name 'TamperProtection' -Value 4 -PropertyType DWord -Force -ErrorAction Stop | Out-Null
                Set-RegDword -Path $defenderPolicy -Name 'DisableTamperProtection' -Value 1
            } catch { Write-ErrLog "TamperProtection(disable) : $($_.Exception.Message)" }

            Update-Progress -Percent 75 -Status 'Stopping/disabling Defender services...'
            $services = @('WinDefend','WdNisSvc','Sense','SecurityHealthService','wscsvc')
            $i = 0
            foreach ($name in $services) {
                $i++
                Update-Progress -Percent (75 + [int](20 * $i / $services.Count)) -Status "Service: $name" -Count $i -Total $services.Count
                try {
                    Stop-Service -Name $name -Force -ErrorAction SilentlyContinue 2>> $script:ErrorLog
                    Set-Service  -Name $name -StartupType Disabled -ErrorAction Stop 2>> $script:ErrorLog
                } catch { Write-ErrLog "$name : $($_.Exception.Message)" }
            }
            $defMode = 'DISABLED'
        }
    }
    '2' {
        $defenderPolicy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender'
        $rtpPolicy      = "$defenderPolicy\Real-Time Protection"
        $sigPolicy      = "$defenderPolicy\Signature Updates"
        $spynetPolicy   = "$defenderPolicy\Spynet"
        $featuresKey    = 'HKLM:\SOFTWARE\Microsoft\Windows Defender\Features'

        Update-Progress -Percent 10 -Status 'Deleting Defender root DWORDs...'
        foreach ($v in @('DisableAntiSpyware','DisableRealtimeMonitoring','DisableAntiVirus',
                         'DisableSpecialRunningModes','DisableRoutinelyTackingAction',
                         'ServiceKeepAlive','DisableTamperProtection')) {
            Remove-RegValue -Path $defenderPolicy -Name $v
        }
        Update-Progress -Percent 40 -Status 'Deleting Real-Time Protection DWORDs...'
        foreach ($v in @('DisableBehaviorMonitoring','DisableOnAccesProtection',
                         'DisableRealtimeMonitoring','DisableScanOnRealtimeEnable')) {
            Remove-RegValue -Path $rtpPolicy -Name $v
        }
        Update-Progress -Percent 60 -Status 'Deleting Signature Updates...'
        Remove-RegValue -Path $sigPolicy -Name 'ForceUpdateFromMU'
        Update-Progress -Percent 75 -Status 'Deleting Spynet DWORD...'
        Remove-RegValue -Path $spynetPolicy -Name 'DisableBlockAtFirstSeen'
        Update-Progress -Percent 90 -Status 'Deleting TamperProtection DWORD...'
        Remove-RegValue -Path $featuresKey -Name 'TamperProtection'
        $defMode = 'RESTORED'
    }
}
$null = Report-Errors
Complete-Step

# =============================================================================
# STEP 2 - DEVICE CLEANUP
# =============================================================================
Start-Step 2
Set-ErrorLog 'sigma_device_cleanup_errors.log'

Update-Progress -Percent 5 -Status 'Scanning for unknown devices...'
$unknown = @(Get-PnpDevice | Where-Object { $_.Status -eq 'Unknown' })
if ($unknown.Count -eq 0) {
    Update-Progress -Percent 25 -Status 'No unknown devices.'
} else {
    $i = 0
    foreach ($d in $unknown) {
        $i++
        Update-Progress -Percent (5 + [int](20 * $i / $unknown.Count)) -Status "Removing unknown: $($d.FriendlyName)" -Count $i -Total $unknown.Count
        pnputil /remove-device $d.InstanceId 2>> $script:ErrorLog | Out-Null
    }
}

Update-Progress -Percent 30 -Status 'Scanning for ghost devices...'
$ghost = @(Get-PnpDevice | Where-Object { $_.Present -eq $false })
if ($ghost.Count -eq 0) {
    Update-Progress -Percent 75 -Status 'No ghost devices.'
} else {
    Write-Log ''
    Write-Log '  Ghost devices found:' Cyan
    foreach ($d in $ghost) { Write-Log ("    $($G.Dot) $($d.FriendlyName)  (Status: $($d.Status))") DarkGray }
    Write-Log ''
    Write-Log '  Removing ghost devices can break old configurations.' Red
    if (Read-Confirm -Prompt 'Proceed with ghost device removal?' -Code 'YES') {
        $i = 0
        foreach ($d in $ghost) {
            $i++
            Update-Progress -Percent (30 + [int](45 * $i / $ghost.Count)) -Status "Removing ghost: $($d.FriendlyName)" -Count $i -Total $ghost.Count
            pnputil /remove-device $d.InstanceId 2>> $script:ErrorLog | Out-Null
        }
    } else {
        Write-Log '  Ghost device removal skipped.' Yellow
    }
}

Update-Progress -Percent 95 -Status 'Rescanning hardware...'
pnputil /scan-devices 2>> $script:ErrorLog | Out-Null
$null = Report-Errors
Complete-Step

# =============================================================================
# STEP 3 - TELEMETRY
# =============================================================================
Start-Step 3
Set-ErrorLog 'sigma_privacy_errors.log'

Update-Progress -Percent 5 -Status 'Writing Telemetry registry keys...'
foreach ($p in @(
    'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection',
    'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Policies\DataCollection')) {
    New-Item -Path $p -Force -ErrorAction SilentlyContinue | Out-Null
    New-ItemProperty -Path $p -Name 'AllowTelemetry' -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
}
New-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' -Name 'Enabled' -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\PolicyManager\default\WiFi\AllowWiFiHotSpotReporting' -Name 'value' -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\WcmSvc\wifinetworkmanager\config' -Name 'AutoConnectAllowedOEM' -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' -Name 'TailoredExperiencesWithDiagnosticDataEnabled' -Value 0 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null

Update-Progress -Percent 30 -Status 'Disabling telemetry services...'
foreach ($s in @('DiagTrack','dmwappushservice')) {
    Stop-Service $s -ErrorAction SilentlyContinue 2>> $script:ErrorLog
    Set-Service  $s -StartupType Disabled -ErrorAction SilentlyContinue 2>> $script:ErrorLog
}

Update-Progress -Percent 50 -Status 'Disabling telemetry scheduled tasks...'
$tasks = @(
    '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser',
    '\Microsoft\Windows\Application Experience\ProgramDataUpdater',
    '\Microsoft\Windows\Application Experience\StartupAppTask',
    '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator',
    '\Microsoft\Windows\Customer Experience Improvement Program\BthSQM',
    '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip',
    '\Microsoft\Windows\Windows Error Reporting\QueueReporting')
$ti = 0
foreach ($t in $tasks) {
    $ti++
    Update-Progress -Percent (50 + [int](20 * $ti / $tasks.Count)) -Status "Task: $(Split-Path $t -Leaf)" -Count $ti -Total $tasks.Count
    Disable-ScheduledTask -TaskPath (Split-Path $t -Parent) -TaskName (Split-Path $t -Leaf) -ErrorAction SilentlyContinue 2>> $script:ErrorLog
}

Update-Progress -Percent 75 -Status 'Disabling background apps (global)...'
New-Item -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' -Name 'LetAppsRunInBackground' -Value 2 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null

Update-Progress -Percent 88 -Status 'Disabling Windows Error Reporting...'
New-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting' -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting' -Name 'Disabled' -Value 1 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
Set-Service  'WerSvc' -StartupType Disabled -ErrorAction SilentlyContinue 2>> $script:ErrorLog
Stop-Service 'WerSvc' -ErrorAction SilentlyContinue 2>> $script:ErrorLog

Update-Progress -Percent 95 -Status 'Disabling Task Scheduler history logging...'
wevtutil set-log 'Microsoft-Windows-TaskScheduler/Operational' /enabled:false 2>> $script:ErrorLog
$null = Report-Errors
Complete-Step

# =============================================================================
# STEP 4 - POWERCfg REGISTRY
# =============================================================================
Start-Step 4
Set-ErrorLog 'sigma_powercfg_registry_errors.log'

$policiesHex = @'
01,00,00,00,02,00,00,00,01,00,00,00,00,00,00,00,02,00,00,00,00,
00,00,00,00,00,00,00,00,00,00,00,2c,01,00,00,32,32,03,03,04,00,00,00,04,00,
00,00,00,00,00,00,00,00,00,00,84,03,00,00,2c,01,00,00,00,00,00,00,84,03,00,
00,00,01,64,64,64,64,00,00
'@
$policiesBytes = [byte[]]($policiesHex -split ',' | ForEach-Object { [Convert]::ToByte($_.Trim(), 16) })
if ($policiesBytes.Count -ne 80) {
    Write-ErrLog "Policies hex parsed to $($policiesBytes.Count) bytes; expected 80."
}

Update-Progress -Percent 30 -Status "Writing CurrentPowerPolicy='4'..."
Set-RegValue -Path 'HKCU:\Control Panel\PowerCfg' -Name 'CurrentPowerPolicy' -Value '4' -Type String

Update-Progress -Percent 70 -Status 'Writing GlobalPowerPolicy hex...'
Set-RegValue -Path 'HKCU:\Control Panel\PowerCfg\GlobalPowerPolicy' -Name 'Policies' -Value $policiesBytes -Type Binary
$null = Report-Errors
Complete-Step

# =============================================================================
# STEP 5 - CPU OPTIMIZATION
# =============================================================================
Start-Step 5
Set-ErrorLog 'sigma_optimization_errors.log'

Update-Progress -Percent 3 -Status 'Activating Ultimate Performance scheme...'
powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 2>> $script:ErrorLog | Out-Null
powercfg -setactive       e9a42b02-d5df-448d-aa00-03f14749eb61 2>> $script:ErrorLog | Out-Null

$cpu = [ordered]@{
    PROCTHROTTLEMIN=100; PROCTHROTTLEMAX=100; PERFBOOSTMODE=5; CPMINCORES=100
    PERFINCTHRESHOLD=1; PERFDECREASETHRESHOLD=100; PERFINCREASEPOLICY=3
    PERFDECREASEPOLICY=0; RESPONSIVENESS=100; PERFORMANCECORES=0; PERFEPP=0
    IDLEDEMOTE=0; IDLEPROMOTE=100; PERFBOOSTPOL=100; SHORTTHREADBOOST=3
    HETEROPOLICY=0; PERFINCRES=0; PERFDECRES=0; RESPENABLETHRESHOLD=100
    RESPPERFFLOOR=100; IDLESTATE=0; PERFAUTONOMOUS=0; PERFAUTONOMOUSACTIVEWINDOW=100
    CPMAXCORES=100; CPEPP=0; CPPARKING=0; CPPARKED=0; CPCONCURRENCY=100
    CPHEADROOM=100; CPLATENCY=100; CPLOAD=100; CPREQUESTS=100; CPRANDOM=0
    MAXFREQ=0; MINFREQ=0; SCHEDPOLICY=2; SHORTTHREADSCHED=2; STARTPOLICY=0
    STOPPOLICY=0; HETEROEPP=0; HETEROPROCESSPOLICY=0; HETEROTHREADPOLICY=0
    PERFDUTYCYCLING=100; PERFDPC=1; PERFEPPBOOST=100; PERFEPPBACKOFF=100
    PERFHISTORY=0; PERFCHECK=0; PERFLATENCY=100; PERFAUTONOMOUSFREQUENCY=0
}
$keys = @($cpu.Keys)
$total = $keys.Count
$idx = 0
foreach ($k in $keys) {
    $idx++
    Update-Progress -Percent (5 + [int](93 * $idx / $total)) -Status ("Applying: $k") -Count $idx -Total $total
    powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR $k $cpu[$k] 2>> $script:ErrorLog | Out-Null
    powercfg /setdcvalueindex SCHEME_CURRENT SUB_PROCESSOR $k $cpu[$k] 2>> $script:ErrorLog | Out-Null
}

Update-Progress -Percent 98 -Status 'Applying extra processor GUID...'
powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR 94d3a615-a899-4ac5-ae2b-e4d8f634367f 1 2>> $script:ErrorLog | Out-Null
powercfg /setdcvalueindex SCHEME_CURRENT SUB_PROCESSOR 94d3a615-a899-4ac5-ae2b-e4d8f634367f 1 2>> $script:ErrorLog | Out-Null

Update-Progress -Percent 99 -Status 'Committing power scheme...'
powercfg -setactive SCHEME_CURRENT 2>> $script:ErrorLog | Out-Null
$null = Report-Errors
Complete-Step

# =============================================================================
# SUMMARY
# =============================================================================
Write-Log ''
Write-Log ('  ' + ($G.ThickLine * (Get-TermWidth - 4))) DarkCyan
Write-Log '    S I G M A   P E R F O R M A N C E S   ' + $G.Dot + '   COMPLETE' Green
Write-Log ('  ' + ($G.ThickLine * (Get-TermWidth - 4))) DarkCyan
Write-Log ''

$total = (Get-Date) - $script:GlobalStart
foreach ($s in $script:Steps) {
    $t = Format-Duration $s.Elapsed
    Write-Log ('  {0} {1}/{2}  {3} {4}' -f $G.Tick, $s.Number, $script:TotalSteps, $s.Name.PadRight(36), $t.PadLeft(8)) Green
}
Write-Log ''
Write-Log ('  Total time: {0}' -f (Format-Duration $total)) Cyan
Write-Log ''
Write-Log '  System reboot required.' Yellow
Write-Log ''
Write-Log '  I hope you created a restore point!' Magenta
Write-Log '  Have a good day.' Cyan
Write-Log ''

$ans = Read-Host '  Press R to reboot now, or Q to quit'
if ($ans -eq 'R' -or $ans -eq 'r') {
    shutdown /r /f /t 0
} else {
    exit 0
}
