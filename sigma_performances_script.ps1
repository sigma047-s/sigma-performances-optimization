#Requires -RunAsAdministrator

# =============================================================================
# SIGMA PERFORMANCES - BAR-ONLY UI + SETTINGS SNAPSHOT
#
#   Header (pinned, 3 lines):
#     line 0: title
#     line 1: [bar] %  elapsed / ETA
#     line 2: Step n/N · name
#
#   Log (append, never cleared):
#     one line per event, printed below the header
#
#   Snapshot:
#     before each step mutates anything, capture current state to
#     %TEMP%\sigma_backup_<yyyyMMdd_HHmmss>\
# =============================================================================

$ErrorActionPreference = 'Continue'
$ProgressPreference    = 'SilentlyContinue'

# -----------------------------------------------------------------------------
# CONSOLE CAPABILITY
# -----------------------------------------------------------------------------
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
        Fill    = '█'
        Empty   = '░'
        Spinner = @('⠋','⠙','⠹','⠸','⠼','⠴','⠦','⠧','⠇','⠏')
        Tick    = '✔'
        Cross   = '✖'
        Arrow   = '▸'
        Bullet  = '·'
        Heavy   = '═'
    }
} else {
    $G = @{
        Fill    = '#'
        Empty   = '-'
        Spinner = @('|','/','-','\')
        Tick    = '+'
        Cross   = 'x'
        Arrow   = '>'
        Bullet  = '.'
        Heavy   = '='
    }
}

# -----------------------------------------------------------------------------
# GLOBAL STATE
# -----------------------------------------------------------------------------
$script:HeaderRows   = 3
$script:HeaderTop    = 0
$script:LogRow       = 0
$script:TotalSteps   = 0
$script:StepIndex    = 0
$script:StepName     = ''
$script:StepStart    = Get-Date
$script:GlobalStart  = Get-Date
$script:SubPercent   = 0
$script:LastDraw     = [datetime]::MinValue
$script:SpinIdx      = 0
$script:ErrorLog     = $null
$script:Failed       = $false
$script:BackupDir    = $null
$script:BackupIndex  = @{}     # stepNumber -> file path

# -----------------------------------------------------------------------------
# LOW-LEVEL HELPERS
# -----------------------------------------------------------------------------
function Get-Width {
    $w = 80
    try { $w = [Console]::WindowWidth } catch {}
    if ($w -lt 60)  { $w = 60 }
    if ($w -gt 200) { $w = 200 }
    return $w
}

function Format-Dur {
    param([timespan]$T)
    if ($T.TotalHours   -ge 1)     { '{0}h {1:00}m'  -f [int]$T.TotalHours, $T.Minutes }
    elseif ($T.TotalMinutes -ge 1) { '{0}m {1:00}s'  -f [int]$T.TotalMinutes, $T.Seconds }
    else                           { '{0:0.0}s'      -f $T.TotalSeconds }
}

function Pad-OrClip {
    param([string]$Text, [int]$Width)
    if ($Text.Length -gt $Width) { return $Text.Substring(0, $Width) }
    return $Text + (' ' * ($Width - $Text.Length))
}

# -----------------------------------------------------------------------------
# HEADER (pinned, 3 lines, redrawn in place)
# -----------------------------------------------------------------------------
function Compute-Overall {
    if ($script:TotalSteps -le 0) { return 0 }
    $completed = [math]::Max(0, $script:StepIndex - 1)
    $pct = (($completed + ($script:SubPercent / 100.0)) / $script:TotalSteps) * 100
    $pct = [math]::Round($pct)
    if ($pct -gt 100) { $pct = 100 }
    if ($pct -lt 0)   { $pct = 0 }
    return $pct
}

function Draw-Header {
    if (-not $script:Interactive) { return }

    $now = Get-Date
    if (($now - $script:LastDraw).TotalMilliseconds -lt 90) { return }
    $script:LastDraw = $now

    $width   = Get-Width
    $overall = Compute-Overall
    $elapsed = $now - $script:GlobalStart

    $eta = '--'
    if ($overall -gt 0) {
        $totalSec = $elapsed.TotalSeconds / ($overall / 100.0)
        $left     = $totalSec - $elapsed.TotalSeconds
        if ($left -le 1) { $eta = 'now' } else { $eta = Format-Dur ([timespan]::FromSeconds($left)) }
    }

    $spinner = $G.Spinner[$script:SpinIdx++ % $G.Spinner.Count]
    $suffix  = (' {0,3}%   {1} / {2}' -f $overall, (Format-Dur $elapsed), $eta)
    $prefix  = "  $spinner ["
    $barW    = $width - $prefix.Length - $suffix.Length - 2
    if ($barW -lt 20) { $barW = 20 }

    $filled = [math]::Round($barW * $overall / 100.0)
    if ($filled -gt $barW) { $filled = $barW }
    $bar = ($G.Fill * $filled) + ($G.Empty * ($barW - $filled))

    $line0 = '  SIGMA PERFORMANCES'
    $line1 = "$prefix$bar]$suffix"
    $line2 = if ($script:TotalSteps -gt 0) {
        $n = if ($script:StepName) { $script:StepName } else { 'Preparing...' }
        ('  Step {0}/{1} {2} {3}' -f $script:StepIndex, $script:TotalSteps, $G.Bullet, $n)
    } else { '' }

    for ($i = 0; $i -lt $script:HeaderRows; $i++) {
        [Console]::SetCursorPosition(0, $script:HeaderTop + $i)
        $text = Pad-OrClip (@($line0, $line1, $line2)[$i]) $width
        switch ($i) {
            0 { Write-Host $text -NoNewline -ForegroundColor DarkCyan }
            1 { Write-Host $text -NoNewline -ForegroundColor Green }
            2 { Write-Host $text -NoNewline -ForegroundColor Cyan }
        }
    }

    $target = [math]::Max($script:LogRow, $script:HeaderTop + $script:HeaderRows + 1)
    if ($target -ge [Console]::BufferHeight) { $target = [Console]::BufferHeight - 1 }
    [Console]::SetCursorPosition(0, $target)
    $script:LogRow = [Console]::CursorTop
}

# -----------------------------------------------------------------------------
# LOG (append-only, below header)
# -----------------------------------------------------------------------------
function Write-Log {
    param(
        [string]$Text = '',
        [ConsoleColor]$Color = 'Gray'
    )
    if (-not $script:Interactive) {
        Write-Host $Text -ForegroundColor $Color
        return
    }
    $width = Get-Width
    $y = $script:LogRow
    $minY = $script:HeaderTop + $script:HeaderRows + 1
    if ($y -lt $minY) { $y = $minY }
    if ($y -ge [Console]::BufferHeight) {
        [Console]::SetCursorPosition(0, [Console]::BufferHeight - 1)
        Write-Host ''
        $script:HeaderTop--
        $y = [Console]::BufferHeight - 1
    }
    [Console]::SetCursorPosition(0, $y)
    Write-Host (Pad-OrClip $Text $width) -ForegroundColor $Color
    $script:LogRow = [Console]::CursorTop
}

function Write-Event {
    param([string]$Kind, [string]$Text)
    switch ($Kind) {
        'done' { Write-Log ('  {0} {1}' -f $G.Tick, $Text) Green }
        'step' { Write-Log ('  {0} {1}' -f $G.Arrow, $Text) Cyan }
        'info' { Write-Log ('    {0} {1}' -f $G.Bullet, $Text) DarkGray }
        'warn' { Write-Log ('    ! {0}' -f $Text) Yellow }
        'err'  { Write-Log ('    {0} {1}' -f $G.Cross, $Text) Red }
        'item' { Write-Log ('    {0} {1}' -f $G.Bullet, $Text) Gray }
        default{ Write-Log $Text }
    }
}

# -----------------------------------------------------------------------------
# UI INIT
# -----------------------------------------------------------------------------
function Initialize-UI {
    if (-not $script:Interactive) { return }
    Clear-Host
    $script:HeaderTop = [Console]::CursorTop
    for ($i = 0; $i -lt $script:HeaderRows; $i++) { Write-Host '' }
    $script:LogRow = [Console]::CursorTop
}

# -----------------------------------------------------------------------------
# STEP API
# -----------------------------------------------------------------------------
function Begin-Run {
    param([int]$TotalSteps)
    $script:TotalSteps  = $TotalSteps
    $script:StepIndex   = 0
    $script:SubPercent  = 0
    $script:GlobalStart = Get-Date
    Draw-Header
}

function Start-Step {
    param([int]$Number, [string]$Name)
    $script:StepIndex  = $Number
    $script:StepName   = $Name
    $script:StepStart  = Get-Date
    $script:SubPercent = 0
    Draw-Header
    Write-Event 'step' ('Step {0}/{1}  {2}' -f $Number, $script:TotalSteps, $Name)
}

function Update-Step {
    param([int]$Percent = -1, [string]$Item)
    if ($Percent -ge 0) {
        if ($Percent -gt $script:SubPercent) { $script:SubPercent = $Percent }
        if ($script:SubPercent -gt 100)      { $script:SubPercent = 100 }
    }
    Draw-Header
    if ($Item) { Write-Event 'item' $Item }
}

function Complete-Step {
    param([string]$Summary)
    $script:SubPercent = 100
    Draw-Header
    $elapsed = (Get-Date) - $script:StepStart
    $msg = if ($Summary) { $Summary } else { $script:StepName }
    Write-Event 'done' ('Step {0}/{1}  {2}  ({3})' -f $script:StepIndex, $script:TotalSteps, $msg, (Format-Dur $elapsed))
}

# -----------------------------------------------------------------------------
# ERROR LOG
# -----------------------------------------------------------------------------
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
        Write-Event 'warn' ('{0} errors  ({1})' -f $count, $script:ErrorLog)
        return $count
    }
    Remove-Item $script:ErrorLog -Force -ErrorAction SilentlyContinue
    return 0
}

# -----------------------------------------------------------------------------
# PROMPTS (below header)
# -----------------------------------------------------------------------------
function Read-Confirm {
    param([string]$Prompt, [string]$Code = 'YES')
    if (-not $script:Interactive) {
        $ans = Read-Host ("$Prompt [$Code]")
        return ($ans -eq $Code)
    }
    $width = Get-Width
    $y = [math]::Max($script:LogRow, $script:HeaderTop + $script:HeaderRows + 1)
    [Console]::SetCursorPosition(0, $y)
    Write-Host (Pad-OrClip ('  ? ' + $Prompt + "  [$Code] ") $width) -NoNewline -ForegroundColor Yellow
    $ans = Read-Host
    $script:LogRow = [Console]::CursorTop
    return ($ans -eq $Code)
}

function Read-Choice {
    param([string]$Prompt)
    if (-not $script:Interactive) { return Read-Host $Prompt }
    $width = Get-Width
    $y = [math]::Max($script:LogRow, $script:HeaderTop + $script:HeaderRows + 1)
    [Console]::SetCursorPosition(0, $y)
    Write-Host (Pad-OrClip ('  ? ' + $Prompt + ' ') $width) -NoNewline -ForegroundColor Yellow
    $ans = Read-Host
    $script:LogRow = [Console]::CursorTop
    return $ans
}

# =============================================================================
# SETTINGS SNAPSHOT
#
#   Every step calls Save-StepSnapshot before touching anything.
#   Each snapshot is a .txt file inside the run's backup folder.
# =============================================================================
function Initialize-Backup {
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $script:BackupDir = Join-Path $env:TEMP "sigma_backup_$stamp"
    New-Item -Path $script:BackupDir -ItemType Directory -Force | Out-Null
    Write-Event 'info' ("snapshot dir: {0}" -f $script:BackupDir)
    return $script:BackupDir
}

function Get-StepBackupPath {
    param([int]$StepNumber, [string]$Label)
    $safe = ($Label -replace '[^\w\-]', '_').ToLower()
    return (Join-Path $script:BackupDir ('step{0}_{1}.txt' -f $StepNumber, $safe))
}

function Save-StepSnapshot {
    param(
        [int]$StepNumber,
        [string]$Label,
        [scriptblock]$Collector
    )
    $path = Get-StepBackupPath -StepNumber $StepNumber -Label $Label
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add("SIGMA PERFORMANCES - SNAPSHOT")
    $lines.Add("Captured : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
    $lines.Add("Step     : $StepNumber ($Label)")
    $lines.Add("Machine  : $env:COMPUTERNAME")
    $lines.Add("User     : $env:USERNAME")
    $lines.Add("-----------------------------------------")
    try {
        & $Collector $lines
    } catch {
        $lines.Add("!! collector failed: $($_.Exception.Message)")
    }
    Set-Content -Path $path -Value $lines -Encoding UTF8
    $script:BackupIndex[$StepNumber] = $path
    Write-Event 'info' ('snapshot saved: {0}' -f (Split-Path $path -Leaf))
    return $path
}

# --- generic collectors -----------------------------------------------------
function Collect-Registry {
    param($Lines, [string[]]$Paths)
    foreach ($p in $Paths) {
        $Lines.Add("")
        $Lines.Add("REG $p")
        if (-not (Test-Path $p)) { $Lines.Add("  <missing>"); continue }
        try {
            $item = Get-Item -Path $p -ErrorAction Stop
            foreach ($name in $item.GetValueNames()) {
                $kind = $item.GetValueKind($name)
                $val  = $item.GetValue($name, $null, 'DoNotExpandEnvironmentNames')
                if ($val -is [byte[]]) {
                    $hex = ($val | ForEach-Object { $_.ToString('X2') }) -join ' '
                    $Lines.Add(("  {0} ({1}) = {2}" -f $name, $kind, $hex))
                } else {
                    $Lines.Add(("  {0} ({1}) = {2}" -f $name, $kind, $val))
                }
            }
        } catch {
            $Lines.Add("  <read failed: $($_.Exception.Message)>")
        }
    }
}

function Collect-Services {
    param($Lines, [string[]]$Names)
    foreach ($n in $Names) {
        $Lines.Add("")
        $Lines.Add("SERVICE $n")
        try {
            $svc = Get-Service -Name $n -ErrorAction Stop
            $Lines.Add("  Status     : $($svc.Status)")
            $Lines.Add("  StartType  : $($svc.StartType)")
        } catch {
            $Lines.Add("  <not found>")
        }
    }
}

function Collect-Tasks {
    param($Lines, [string[]]$Paths)
    foreach ($p in $Paths) {
        $Lines.Add("")
        $Lines.Add("TASK $p")
        try {
            $task = Get-ScheduledTask -TaskPath (Split-Path $p -Parent) -TaskName (Split-Path $p -Leaf) -ErrorAction Stop
            $Lines.Add("  State : $($task.State)")
        } catch {
            $Lines.Add("  <not found>")
        }
    }
}

function Collect-PowerCfg {
    param($Lines)
    $Lines.Add("")
    $Lines.Add("POWER SCHEME")
    try {
        $cur = powercfg -getactivescheme
        $Lines.Add("  Active : $cur")
    } catch { $Lines.Add("  <read failed>") }
    $Lines.Add("")
    $Lines.Add("PROCESSOR SUBGROUP (SCHEME_CURRENT)")
    foreach ($setting in @('PROCTHROTTLEMIN','PROCTHROTTLEMAX','PERFBOOSTMODE','CPMINCORES')) {
        try {
            $out = powercfg -query SCHEME_CURRENT SUB_PROCESSOR $setting 2>$null
            $Lines.Add("  $setting :")
            foreach ($ln in $out) { if ($ln -match 'Current') { $Lines.Add("    $($ln.Trim())") } }
        } catch {}
    }
}

# =============================================================================
# REGISTRY / SERVICE HELPERS
# =============================================================================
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
Initialize-UI

Write-Log ''
Write-Log ('  ' + ($G.Heavy * (Get-Width - 4))) DarkCyan
Write-Log '    S I G M A   P E R F O R M A N C E S' Green
Write-Log ('  ' + ($G.Heavy * (Get-Width - 4))) DarkCyan
Write-Log ''
Write-Log '  Applied optimizations, in order:' Yellow
Write-Log '    1) Windows Defender    disable OR restore (you choose)' Yellow
Write-Log '    2) Device Cleanup      unknown + ghost devices' Yellow
Write-Log '    3) Telemetry Removal   services, tasks, keys, WER' Yellow
Write-Log '    4) PowerCfg Registry   policy values' Yellow
Write-Log '    5) CPU Optimization    AC + DC processor settings' Yellow
Write-Log ''
Write-Log '  Every step will snapshot its target settings first.' DarkGray
Write-Log '  Make sure you have a System Restore point.' Red
Write-Log ''

if (-not (Read-Confirm -Prompt 'Proceed with ALL optimizations?' -Code 'Y')) {
    Write-Log ''
    Write-Log '  Exiting. No changes made.' Cyan
    Start-Sleep -Milliseconds 700
    exit 0
}

$null = Initialize-Backup
Write-Log ''

# =============================================================================
# RUN
# =============================================================================
Begin-Run -TotalSteps 5

# -----------------------------------------------------------------------------
# STEP 1 - WINDOWS DEFENDER
# -----------------------------------------------------------------------------
Start-Step 1 'Windows Defender'

Write-Event 'info' 'Choose action:'
Write-Log '        1) DISABLE    write policy DWORDs and stop Defender services' White
Write-Log '        2) RESTORE    remove the DWORDs written by this script' White
Write-Log '        3) SKIP       leave Defender untouched' White
$defChoice = Read-Choice -Prompt 'Enter 1, 2 or 3'

Set-ErrorLog 'sigma_defender_errors.log'
$defMode = 'SKIPPED'

# snapshot regardless of choice - useful for audit
$defenderPolicy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender'
$rtpPolicy      = "$defenderPolicy\Real-Time Protection"
$sigPolicy      = "$defenderPolicy\Signature Updates"
$spynetPolicy   = "$defenderPolicy\Spynet"
$featuresKey    = 'HKLM:\SOFTWARE\Microsoft\Windows Defender\Features'

$null = Save-StepSnapshot -StepNumber 1 -Label 'Windows Defender' -Collector {
    param($Lines)
    Collect-Registry -Lines $Lines -Paths @($defenderPolicy, $rtpPolicy, $sigPolicy, $spynetPolicy, $featuresKey)
    Collect-Services -Lines $Lines -Names @('WinDefend','WdNisSvc','Sense','SecurityHealthService','wscsvc')
}

if ($defChoice -eq '1') {
    if (Read-Confirm -Prompt 'Type YES to confirm DISABLE Defender' -Code 'YES') {
        Update-Step -Percent 10 -Item 'Writing root policy DWORDs'
        foreach ($v in @('DisableAntiSpyware','DisableRealtimeMonitoring','DisableAntiVirus',
                         'DisableSpecialRunningModes','DisableRoutinelyTackingAction','ServiceKeepAlive')) {
            Set-RegDword -Path $defenderPolicy -Name $v -Value 1
        }
        Update-Step -Percent 25 -Item 'Writing Real-Time Protection DWORDs'
        if (-not (Test-Path $rtpPolicy)) { New-Item -Path $rtpPolicy -Force | Out-Null }
        foreach ($v in @('DisableBehaviorMonitoring','DisableOnAccesProtection',
                         'DisableRealtimeMonitoring','DisableScanOnRealtimeEnable')) {
            Set-RegDword -Path $rtpPolicy -Name $v -Value 1
        }
        Update-Step -Percent 35 -Item 'Writing Signature Updates'
        if (-not (Test-Path $sigPolicy)) { New-Item -Path $sigPolicy -Force | Out-Null }
        Set-RegDword -Path $sigPolicy -Name 'ForceUpdateFromMU' -Value 1
        Update-Step -Percent 45 -Item 'Writing Spynet DWORD'
        if (-not (Test-Path $spynetPolicy)) { New-Item -Path $spynetPolicy -Force | Out-Null }
        Set-RegDword -Path $spynetPolicy -Name 'DisableBlockAtFirstSeen' -Value 1
        Update-Step -Percent 60 -Item 'Disabling Tamper Protection'
        try {
            if (-not (Test-Path $featuresKey)) { New-Item -Path $featuresKey -Force | Out-Null }
            New-ItemProperty -Path $featuresKey -Name 'TamperProtection' -Value 4 -PropertyType DWord -Force -ErrorAction Stop | Out-Null
            Set-RegDword -Path $defenderPolicy -Name 'DisableTamperProtection' -Value 1
        } catch { Write-ErrLog "TamperProtection(disable) : $($_.Exception.Message)" }
        $services = @('WinDefend','WdNisSvc','Sense','SecurityHealthService','wscsvc')
        $i = 0
        foreach ($name in $services) {
            $i++
            Update-Step -Percent (75 + [int](20 * $i / $services.Count)) -Item "Service: $name"
            try {
                Stop-Service -Name $name -Force -ErrorAction SilentlyContinue 2>> $script:ErrorLog
                Set-Service  -Name $name -StartupType Disabled -ErrorAction Stop 2>> $script:ErrorLog
            } catch { Write-ErrLog "$name : $($_.Exception.Message)" }
        }
        $defMode = 'DISABLED'
    } else {
        Write-Event 'warn' 'Disable not confirmed, skipping Defender'
    }
}
elseif ($defChoice -eq '2') {
    Update-Step -Percent 10 -Item 'Deleting root policy DWORDs'
    foreach ($v in @('DisableAntiSpyware','DisableRealtimeMonitoring','DisableAntiVirus',
                     'DisableSpecialRunningModes','DisableRoutinelyTackingAction',
                     'ServiceKeepAlive','DisableTamperProtection')) {
        Remove-RegValue -Path $defenderPolicy -Name $v
    }
    Update-Step -Percent 40 -Item 'Deleting Real-Time Protection DWORDs'
    foreach ($v in @('DisableBehaviorMonitoring','DisableOnAccesProtection',
                     'DisableRealtimeMonitoring','DisableScanOnRealtimeEnable')) {
        Remove-RegValue -Path $rtpPolicy -Name $v
    }
    Update-Step -Percent 60 -Item 'Deleting Signature Updates'
    Remove-RegValue -Path $sigPolicy -Name 'ForceUpdateFromMU'
    Update-Step -Percent 75 -Item 'Deleting Spynet DWORD'
    Remove-RegValue -Path $spynetPolicy -Name 'DisableBlockAtFirstSeen'
    Update-Step -Percent 90 -Item 'Deleting TamperProtection DWORD'
    Remove-RegValue -Path $featuresKey -Name 'TamperProtection'
    $defMode = 'RESTORED'
}
else {
    Write-Event 'warn' 'Defender step skipped'
}

$null = Report-Errors
Complete-Step ('Windows Defender - {0}' -f $defMode)

# -----------------------------------------------------------------------------
# STEP 2 - DEVICE CLEANUP
# -----------------------------------------------------------------------------
Start-Step 2 'Device Cleanup'
Set-ErrorLog 'sigma_device_cleanup_errors.log'

$null = Save-StepSnapshot -StepNumber 2 -Label 'Device Cleanup' -Collector {
    param($Lines)
    Collect-Registry -Lines $Lines -Paths @('HKLM:\SYSTEM\CurrentControlSet\Enum')
    $Lines.Add('')
    $Lines.Add('PNP DEVICES (unknown + non-present)')
    try {
        $devs = Get-PnpDevice | Where-Object { $_.Status -eq 'Unknown' -or $_.Present -eq $false }
        foreach ($d in $devs) {
            $Lines.Add(("  {0}  |  Present={1}  |  Status={2}  |  Class={3}" -f $d.FriendlyName, $d.Present, $d.Status, $d.Class))
            $Lines.Add(("    InstanceId: {0}" -f $d.InstanceId))
        }
    } catch { $Lines.Add("  <read failed: $($_.Exception.Message)>") }
}

Update-Step -Percent 5 -Item 'Scanning for unknown devices'
$unknown = @(Get-PnpDevice | Where-Object { $_.Status -eq 'Unknown' })
if ($unknown.Count -eq 0) {
    Update-Step -Percent 25 -Item 'No unknown devices'
} else {
    $i = 0
    foreach ($d in $unknown) {
        $i++
        Update-Step -Percent (5 + [int](20 * $i / $unknown.Count)) -Item ("remove unknown: {0}" -f $d.FriendlyName)
        pnputil /remove-device $d.InstanceId 2>> $script:ErrorLog | Out-Null
    }
}

Update-Step -Percent 30 -Item 'Scanning for ghost devices'
$ghost = @(Get-PnpDevice | Where-Object { $_.Present -eq $false })
if ($ghost.Count -eq 0) {
    Update-Step -Percent 75 -Item 'No ghost devices'
} else {
    Write-Event 'info' ("{0} ghost devices found:" -f $ghost.Count)
    foreach ($d in $ghost) { Write-Event 'item' ("- {0}  (Status: {1})" -f $d.FriendlyName, $d.Status) }
    if (Read-Confirm -Prompt 'Remove ghost devices?' -Code 'YES') {
        $i = 0
        foreach ($d in $ghost) {
            $i++
            Update-Step -Percent (30 + [int](45 * $i / $ghost.Count)) -Item ("remove ghost: {0}" -f $d.FriendlyName)
            pnputil /remove-device $d.InstanceId 2>> $script:ErrorLog | Out-Null
        }
    } else {
        Write-Event 'warn' 'Ghost device removal skipped'
    }
}

Update-Step -Percent 95 -Item 'Rescanning hardware'
pnputil /scan-devices 2>> $script:ErrorLog | Out-Null
$null = Report-Errors
Complete-Step ('Device Cleanup - {0} unknown, {1} ghost handled' -f $unknown.Count, $ghost.Count)

# -----------------------------------------------------------------------------
# STEP 3 - TELEMETRY
# -----------------------------------------------------------------------------
Start-Step 3 'Telemetry & Tracking Removal'
Set-ErrorLog 'sigma_privacy_errors.log'

$telemetryServices = @('DiagTrack','dmwappushservice')
$telemetryTasks = @(
    '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser',
    '\Microsoft\Windows\Application Experience\ProgramDataUpdater',
    '\Microsoft\Windows\Application Experience\StartupAppTask',
    '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator',
    '\Microsoft\Windows\Customer Experience Improvement Program\BthSQM',
    '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip',
    '\Microsoft\Windows\Windows Error Reporting\QueueReporting')

$null = Save-StepSnapshot -StepNumber 3 -Label 'Telemetry Removal' -Collector {
    param($Lines)
    Collect-Registry -Lines $Lines -Paths @(
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection',
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection',
        'HKLM:\SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Policies\DataCollection',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo',
        'HKLM:\SOFTWARE\Microsoft\PolicyManager\default\WiFi\AllowWiFiHotSpotReporting',
        'HKLM:\SOFTWARE\Microsoft\WcmSvc\wifinetworkmanager\config',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy',
        'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy',
        'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting')
    Collect-Services -Lines $Lines -Names @($telemetryServices + @('WerSvc'))
    Collect-Tasks -Lines $Lines -Paths $telemetryTasks
    $Lines.Add('')
    $Lines.Add('EVENT LOG STATE')
    try {
        $wev = wevtutil get-log 'Microsoft-Windows-TaskScheduler/Operational' 2>$null
        foreach ($ln in $wev) { if ($ln -match 'enabled') { $Lines.Add("  $($ln.Trim())") } }
    } catch { $Lines.Add('  <read failed>') }
}

Update-Step -Percent 5 -Item 'Writing DataCollection policy keys'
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

Update-Step -Percent 30 -Item 'Disabling telemetry services'
foreach ($s in $telemetryServices) {
    Update-Step -Item "service: $s"
    Stop-Service $s -ErrorAction SilentlyContinue 2>> $script:ErrorLog
    Set-Service  $s -StartupType Disabled -ErrorAction SilentlyContinue 2>> $script:ErrorLog
}

Update-Step -Percent 50 -Item 'Disabling telemetry scheduled tasks'
$ti = 0
foreach ($t in $telemetryTasks) {
    $ti++
    Update-Step -Percent (50 + [int](20 * $ti / $telemetryTasks.Count)) -Item ("task: {0}" -f (Split-Path $t -Leaf))
    Disable-ScheduledTask -TaskPath (Split-Path $t -Parent) -TaskName (Split-Path $t -Leaf) -ErrorAction SilentlyContinue 2>> $script:ErrorLog
}

Update-Step -Percent 75 -Item 'Disabling background apps (global policy)'
New-Item -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AppPrivacy' -Name 'LetAppsRunInBackground' -Value 2 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null

Update-Step -Percent 88 -Item 'Disabling Windows Error Reporting'
New-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting' -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting' -Name 'Disabled' -Value 1 -PropertyType DWord -Force -ErrorAction SilentlyContinue | Out-Null
Set-Service  'WerSvc' -StartupType Disabled -ErrorAction SilentlyContinue 2>> $script:ErrorLog
Stop-Service 'WerSvc' -ErrorAction SilentlyContinue 2>> $script:ErrorLog

Update-Step -Percent 95 -Item 'Disabling Task Scheduler history logging'
wevtutil set-log 'Microsoft-Windows-TaskScheduler/Operational' /enabled:false 2>> $script:ErrorLog
$null = Report-Errors
Complete-Step 'Telemetry & Tracking Removal'

# -----------------------------------------------------------------------------
# STEP 4 - POWERCfg REGISTRY
# -----------------------------------------------------------------------------
Start-Step 4 'PowerCfg Registry'
Set-ErrorLog 'sigma_powercfg_registry_errors.log'

$null = Save-StepSnapshot -StepNumber 4 -Label 'PowerCfg Registry' -Collector {
    param($Lines)
    Collect-Registry -Lines $Lines -Paths @(
        'HKCU:\Control Panel\PowerCfg',
        'HKCU:\Control Panel\PowerCfg\GlobalPowerPolicy')
    Collect-PowerCfg -Lines $Lines
}

$policiesHex = @'
01,00,00,00,02,00,00,00,01,00,00,00,00,00,00,00,02,00,00,00,00,
00,00,00,00,00,00,00,00,00,00,00,2c,01,00,00,32,32,03,03,04,00,00,00,04,00,
00,00,00,00,00,00,00,00,00,00,84,03,00,00,2c,01,00,00,00,00,00,00,84,03,00,
00,00,01,64,64,64,64,00,00
'@
$policiesBytes = [byte[]]($policiesHex -split ',' | ForEach-Object { [Convert]::ToByte($_.Trim(), 16) })
if ($policiesBytes.Count -ne 80) { Write-ErrLog "Policies hex parsed to $($policiesBytes.Count) bytes; expected 80." }

Update-Step -Percent 30 -Item "CurrentPowerPolicy = '4'"
Set-RegValue -Path 'HKCU:\Control Panel\PowerCfg' -Name 'CurrentPowerPolicy' -Value '4' -Type String

Update-Step -Percent 70 -Item 'GlobalPowerPolicy Policies blob'
Set-RegValue -Path 'HKCU:\Control Panel\PowerCfg\GlobalPowerPolicy' -Name 'Policies' -Value $policiesBytes -Type Binary
$null = Report-Errors
Complete-Step 'PowerCfg Registry'

# -----------------------------------------------------------------------------
# STEP 5 - CPU OPTIMIZATION
# -----------------------------------------------------------------------------
Start-Step 5 'CPU Optimization'
Set-ErrorLog 'sigma_optimization_errors.log'

$null = Save-StepSnapshot -StepNumber 5 -Label 'CPU Optimization' -Collector {
    param($Lines)
    Collect-PowerCfg -Lines $Lines
}

Update-Step -Percent 3 -Item 'Activating Ultimate Performance scheme'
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
    Update-Step -Percent (5 + [int](93 * $idx / $total)) -Item ("powercfg: $k")
    powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR $k $cpu[$k] 2>> $script:ErrorLog | Out-Null
    powercfg /setdcvalueindex SCHEME_CURRENT SUB_PROCESSOR $k $cpu[$k] 2>> $script:ErrorLog | Out-Null
}

Update-Step -Percent 98 -Item 'Applying extra processor GUID'
powercfg /setacvalueindex SCHEME_CURRENT SUB_PROCESSOR 94d3a615-a899-4ac5-ae2b-e4d8f634367f 1 2>> $script:ErrorLog | Out-Null
powercfg /setdcvalueindex SCHEME_CURRENT SUB_PROCESSOR 94d3a615-a899-4ac5-ae2b-e4d8f634367f 1 2>> $script:ErrorLog | Out-Null

Update-Step -Percent 99 -Item 'Committing power scheme'
powercfg -setactive SCHEME_CURRENT 2>> $script:ErrorLog | Out-Null
$null = Report-Errors
Complete-Step 'CPU Optimization'

# =============================================================================
# SUMMARY
# =============================================================================
$script:SubPercent = 100
Draw-Header

$elapsed = (Get-Date) - $script:GlobalStart
Write-Log ''
Write-Log ('  ' + ($G.Heavy * (Get-Width - 4))) DarkCyan
if ($script:Failed) {
    Write-Log '    COMPLETED WITH ERRORS' Red
} else {
    Write-Log '    COMPLETE' Green
}
Write-Log ('  ' + ($G.Heavy * (Get-Width - 4))) DarkCyan
Write-Log ('  Total time : {0}' -f (Format-Dur $elapsed)) Cyan
Write-Log ('  Snapshots  : {0}' -f $script:BackupDir) Cyan
Write-Log ''
foreach ($k in ($script:BackupIndex.Keys | Sort-Object)) {
    Write-Log ('    step{0} {1}' -f $k, (Split-Path $script:BackupIndex[$k] -Leaf)) DarkGray
}
Write-Log ''
Write-Log '  Reboot required to finish applying changes.' Yellow
Write-Log '  I hope you created a restore point.' Magenta
Write-Log ''

$ans = Read-Choice -Prompt 'Press R to reboot now, or Q to quit'
if ($ans -eq 'R' -or $ans -eq 'r') { shutdown /r /f /t 0 }
exit 0
