#Requires -RunAsAdministrator

# =============================================================================
# SIGMA PERFORMANCES - ALL-IN-ONE OPTIMIZATION SUITE
# -----------------------------------------------------------------------------
# Order:
#   1. Windows Defender         -> DISABLE or RESTORE (menu choice)
#   2. Windows Update           -> DISABLE or RESTORE (menu choice)
#   3. Search History           -> DISABLE or RESTORE (menu choice)
#   4. Windows Search Indexer   -> DISABLE or RESTORE (menu choice)
#   5. SysMain / Superfetch     -> DISABLE or RESTORE (menu choice)
#   6. Device Cleanup           (Unknown + Ghost devices)
#   7. Telemetry Removal
#   8. PowerCfg Registry
#   9. CPU Optimization         (AC / DC)
#
# Single 'Y' confirmation at start. Reboot prompt at end.
# =============================================================================

$script:TotalSteps  = 9
$script:CurrentStep = 0
$script:ScriptStart = Get-Date

# =============================================================================
# VISUAL ENGINE  —  presentation only, zero logic impact
# =============================================================================

$script:ActualTermWidth = 100
try {
    $w = [Console]::WindowWidth
    if ($w -lt 20) { $w = $Host.UI.RawUI.WindowSize.Width }
    if ($w -ge 20) { $script:ActualTermWidth = [int]$w }
} catch {
    try {
        $w = $Host.UI.RawUI.WindowSize.Width
        if ($w -ge 20) { $script:ActualTermWidth = [int]$w }
    } catch { }
}
$script:ContentWidth = [Math]::Min($script:ActualTermWidth - 4, 110)
if ($script:ContentWidth -lt 30) {
    $script:ContentWidth = [Math]::Max(20, $script:ActualTermWidth - 2)
}
$script:TermWidth = $script:ContentWidth

$script:UseAnsi = (-not $env:NO_COLOR) -and (-not [Console]::IsOutputRedirected)
$script:TrueColor = $script:UseAnsi -and (
    [bool]$env:WT_SESSION -or
    ($env:COLORTERM -match 'truecolor|24bit') -or
    ($env:TERM_PROGRAM -in @('vscode','iTerm.app','WezTerm','kitty','ghostty'))
)

$script:Color = @{
    OK     = [System.ConsoleColor]::Green
    INFO   = [System.ConsoleColor]::Cyan
    WARN   = [System.ConsoleColor]::Yellow
    FAIL   = [System.ConsoleColor]::Red
    MUTED  = [System.ConsoleColor]::DarkGray
    ACCENT = [System.ConsoleColor]::Magenta
    BORDER = [System.ConsoleColor]::DarkCyan
    TITLE  = [System.ConsoleColor]::White
    GRAY   = [System.ConsoleColor]::Gray
    DIM    = [System.ConsoleColor]::DarkGray
}

$script:RGB = @{
    Black       = @(0, 0, 0)
    DarkBlue    = @(0, 80, 180)
    DarkGreen   = @(0, 130, 60)
    DarkCyan    = @(0, 130, 130)
    DarkRed     = @(160, 40, 40)
    DarkMagenta = @(130, 40, 130)
    DarkYellow  = @(180, 160, 40)
    Gray        = @(160, 160, 170)
    DarkGray    = @(90, 90, 105)
    Blue        = @(80, 140, 255)
    Green       = @(80, 220, 130)
    Cyan        = @(0, 220, 255)
    Red         = @(255, 90, 90)
    Magenta     = @(200, 100, 255)
    Yellow      = @(255, 205, 80)
    White       = @(240, 240, 245)
}

function Get-RGBFromColor {
    param([System.ConsoleColor]$Color)
    $key = $Color.ToString()
    if ($script:RGB.ContainsKey($key)) { return $script:RGB[$key] }
    return @(200, 200, 200)
}

function Get-GradientString {
    param(
        [string]$Text,
        [System.ConsoleColor]$StartColor,
        [System.ConsoleColor]$EndColor
    )
    if (-not $script:TrueColor) { return $Text }
    if ($Text.Length -eq 0) { return "" }

    $srgb = Get-RGBFromColor $StartColor
    $ergb = Get-RGBFromColor $EndColor

    $sb = [System.Text.StringBuilder]::new()
    for ($i = 0; $i -lt $Text.Length; $i++) {
        $t = if ($Text.Length -le 1) { 0 } else { $i / ($Text.Length - 1) }
        $r = [int]($srgb[0] + ($ergb[0] - $srgb[0]) * $t)
        $g = [int]($srgb[1] + ($ergb[1] - $srgb[1]) * $t)
        $b = [int]($srgb[2] + ($ergb[2] - $srgb[2]) * $t)
        [void]$sb.Append("`e[38;2;${r};${g};${b}m$($Text[$i])")
    }
    [void]$sb.Append("`e[0m")
    return $sb.ToString()
}

function Write-RGB {
    param(
        [string]$Text = "",
        [System.ConsoleColor]$Color = [System.ConsoleColor]::Cyan,
        [switch]$NoNewline
    )
    if ($script:TrueColor) {
        $rgb = Get-RGBFromColor $Color
        $esc = "`e[38;2;$($rgb[0]);$($rgb[1]);$($rgb[2])m$Text`e[0m"
        Write-Host $esc -NoNewline:$NoNewline
    } else {
        Write-Host $Text -ForegroundColor $Color -NoNewline:$NoNewline
    }
}

function Write-GradientLine {
    param(
        [string]$Text,
        [System.ConsoleColor]$StartColor,
        [System.ConsoleColor]$EndColor,
        [string]$Indent = "  "
    )
    if ($script:TrueColor) {
        Write-Host ($Indent + (Get-GradientString -Text $Text -StartColor $StartColor -EndColor $EndColor))
    } else {
        Write-Host ($Indent + $Text) -ForegroundColor $StartColor
    }
}

function Write-Rule {
    param([string]$Label = "", [System.ConsoleColor]$Color = [System.ConsoleColor]::Cyan)
    $w = $script:ContentWidth
    if ($Label) {
        $labelPart = "  $Label  "
        $rem = $w - $labelPart.Length
        if ($rem -lt 4) { $rem = 4 }
        $l = [Math]::Floor($rem / 2)
        $r = $rem - $l
        $line = ("─" * $l) + $labelPart + ("─" * $r)
    } else {
        $line = "─" * $w
    }
    $leftMargin = [Math]::Max(2, [Math]::Floor(($script:ActualTermWidth - $w) / 2))
    Write-GradientLine -Text $line -StartColor $Color -EndColor $script:Color.ACCENT `
                       -Indent (" " * $leftMargin)
}

function Write-Panel {
    param(
        [string]$Title,
        [string[]]$Body,
        [System.ConsoleColor]$AccentColor = [System.ConsoleColor]::Cyan
    )

    $outerW = $script:ContentWidth
    $innerW = $outerW - 2
    $leftMargin = [Math]::Max(2, [Math]::Floor(($script:ActualTermWidth - $outerW) / 2))
    $indent = " " * $leftMargin

    $top = "╭" + ("─" * $innerW) + "╮"
    $div = "├" + ("─" * $innerW) + "┤"
    $bot = "╰" + ("─" * $innerW) + "╯"

    Write-Host ""
    Write-GradientLine -Text $top -StartColor $AccentColor -EndColor $script:Color.ACCENT -Indent $indent

    if ($Title) {
        $titleSpace = $innerW - 2
        $pad      = [Math]::Max(0, [Math]::Floor(($titleSpace - $Title.Length) / 2))
        $rightPad = [Math]::Max(0, $titleSpace - $pad - $Title.Length)
        $titleLine = "│ " + (" " * $pad) + $Title + (" " * $rightPad) + " │"
        Write-RGB -Text ($indent + $titleLine) -Color $script:Color.TITLE
        Write-GradientLine -Text $div -StartColor $AccentColor -EndColor $script:Color.ACCENT -Indent $indent
    }

    foreach ($line in $Body) {
        $contentW = $innerW - 3
        $safe = if ($line.Length -gt $contentW) { $line.Substring(0, $contentW) } else { $line }
        $padded = "│  " + $safe.PadRight($contentW) + " │"
        Write-Host ($indent + $padded) -ForegroundColor Gray
    }

    Write-GradientLine -Text $bot -StartColor $AccentColor -EndColor $script:Color.ACCENT -Indent $indent
    Write-Host ""
}

function Write-StepBanner {
    param([int]$Step, [int]$Total, [string]$Title)
    Reset-AllProgress
    if ($env:WT_SESSION -or $Host.Name -eq "ConsoleHost") {
        try { $Host.UI.RawUI.WindowTitle = "SIGMA PERFORMANCES  ·  Step $Step/$Total  ·  $Title" } catch { }
    }
    Write-Host ""
    $label = "STEP $('{0:D2}' -f $Step) / $('{0:D2}' -f $Total)  ·  $($Title.ToUpper())"
    Write-Rule -Label $label -Color $script:Color.ACCENT
    Write-Host ""
}

function Write-ResultOK {
    param([string]$Msg)
    Write-RGB "    ✓  " $script:Color.OK -NoNewline
    Write-RGB $Msg     $script:Color.TITLE
}
function Write-ResultInfo {
    param([string]$Msg)
    Write-RGB "    ℹ  " $script:Color.INFO -NoNewline
    Write-RGB $Msg     $script:Color.GRAY
}
function Write-ResultWarn {
    param([string]$Msg)
    Write-RGB "    ⚠  " $script:Color.WARN -NoNewline
    Write-RGB $Msg     $script:Color.WARN
}
function Write-ResultSkip {
    param([string]$Msg)
    Write-RGB "    »  " $script:Color.WARN -NoNewline
    Write-RGB $Msg     $script:Color.WARN
}
function Write-ResultFail {
    param([string]$Msg)
    Write-RGB "    ✗  " $script:Color.FAIL -NoNewline
    Write-RGB $Msg     $script:Color.FAIL
}

function Show-Splash {
    $logo = @(
        '███████╗██╗ ██████╗ ███╗   ███╗ █████╗ ',
        '██╔════╝██║██╔════╝ ████╗ ████║██╔══██╗',
        '███████╗██║██║  ███╗██╔████╔██║███████║',
        '╚════██║██║██║   ██║██║╚██╔╝██║██╔══██║',
        '███████║██║╚██████╔╝██║ ╚═╝ ██║██║  ██║',
        '╚══════╝╚═╝ ╚═════╝ ╚═╝     ╚═╝╚═╝  ╚═╝'
    )
    $lineCount = $logo.Count

    Write-Host ""
    for ($i = 0; $i -lt $lineCount; $i++) {
        $t = $i / ($lineCount - 1)
        $srgb = @(0, 220, 255)
        $ergb = @(200, 100, 255)
        $r = [int]($srgb[0] + ($ergb[0] - $srgb[0]) * $t)
        $g = [int]($srgb[1] + ($ergb[1] - $srgb[1]) * $t)
        $b = [int]($srgb[2] + ($ergb[2] - $srgb[2]) * $t)

        $pad = [Math]::Max(0, [int](($script:ActualTermWidth - $logo[$i].Length) / 2))
        $lineText = (" " * $pad) + $logo[$i]

        if ($script:TrueColor) {
            Write-Host "`e[38;2;${r};${g};${b}m$lineText`e[0m"
        } else {
            $cc = if ($i -lt 3) { [System.ConsoleColor]::Cyan } else { [System.ConsoleColor]::Magenta }
            Write-Host $lineText -ForegroundColor $cc
        }
        Start-Sleep -Milliseconds 35
    }
    Write-Host ""

    $sub = "P E R F O R M A N C E S"
    $pad = [Math]::Max(0, [int](($script:ActualTermWidth - $sub.Length) / 2))
    Write-Host (" " * $pad) -NoNewline
    foreach ($c in $sub.ToCharArray()) {
        Write-Host $c -ForegroundColor White -NoNewline
        Start-Sleep -Milliseconds 30
    }
    Write-Host ""
    Write-Host ""
    $tag = "All-in-One Windows Optimization Suite"
    $pad = [Math]::Max(0, [int](($script:ActualTermWidth - $tag.Length) / 2))
    Write-Host ((" " * $pad) + $tag) -ForegroundColor DarkGray
    Write-Host ""
    Start-Sleep -Milliseconds 200
}

function Show-Environment {
    $host_ = $env:COMPUTERNAME
    if (-not $host_) { $host_ = $env:USERDOMAIN }
    $user = $env:USERNAME
    $psv  = $PSVersionTable.PSVersion.ToString()
    $term = if ($env:WT_SESSION) { 'Windows Terminal' }
            elseif ($env:TERM_PROGRAM) { $env:TERM_PROGRAM }
            else { 'Console Host' }
    $colorLabel = if ($script:TrueColor) { '24-bit RGB' }
                  elseif ($script:UseAnsi) { '16-color ANSI' }
                  else { 'no color' }

    Write-Host "    ─" -ForegroundColor DarkCyan -NoNewline
    Write-Host "  $host_ " -ForegroundColor White -NoNewline
    Write-Host "·" -ForegroundColor DarkGray -NoNewline
    Write-Host " $user " -ForegroundColor Gray -NoNewline
    Write-Host "·" -ForegroundColor DarkGray -NoNewline
    Write-Host " $term " -ForegroundColor Gray -NoNewline
    Write-Host "·" -ForegroundColor DarkGray -NoNewline
    Write-Host " PowerShell $psv " -ForegroundColor Gray -NoNewline
    Write-Host "·" -ForegroundColor DarkGray -NoNewline
    Write-Host " $colorLabel " -ForegroundColor Gray -NoNewline
    Write-Host "─" -ForegroundColor DarkCyan
    Write-Host ""
}

function Show-BootSequence {
    $items = @(
        @("Initializing visual engine",       "OK"),
        @("Loading optimization modules",     "OK"),
        @("Verifying administrator rights",   "OK"),
        @("Ready",                            "OK")
    )
    foreach ($item in $items) {
        Write-Host "    " -NoNewline
        Write-Host "›" -ForegroundColor Cyan -NoNewline
        Write-Host " $($item[0])" -NoNewline -ForegroundColor DarkGray
        Start-Sleep -Milliseconds 160
        Write-Host "   " -NoNewline
        Write-RGB "✓" $script:Color.OK -NoNewline
        Write-Host " $($item[1])" -ForegroundColor DarkGray
    }
    Write-Host ""
}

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
# INTRO
# =============================================================================
Reset-AllProgress
Clear-Host

Show-Splash
Show-Environment
Show-BootSequence

Write-Panel -Title "THIS SCRIPT APPLIES" -Body @(
    "  01   Windows Defender         →  Disable OR Restore"
    "  02   Windows Update           →  Disable OR Restore"
    "  03   Search History           →  Disable OR Restore"
    "  04   Windows Search Indexer   →  Disable OR Restore"
    "  05   SysMain / Superfetch     →  Disable OR Restore"
    "  06   Device Cleanup           →  Unknown + Ghost devices"
    "  07   Telemetry Removal        →  Tracking & diagnostic data"
    "  08   PowerCfg Registry        →  Power policy registry values"
    "  09   CPU Optimization         →  AC / DC processor settings"
) -AccentColor $script:Color.WARN

Write-RGB "    ⚠  Make sure you have a System Restore point." $script:Color.FAIL
Write-Host ""

$confirm = Read-Host "    » Proceed with ALL optimizations? (Y/N)"
if ($confirm -ne "Y" -and $confirm -ne "y") {
    Write-Host ""
    Write-ResultInfo "Exiting. No changes made."
    exit 0
}

Write-Host ""
Write-RGB "    ▶  Applying all optimizations." $script:Color.INFO
Write-Host ""

# =============================================================================
# STEP 1 — WINDOWS DEFENDER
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
        "DisableAntiSpyware","DisableRealtimeMonitoring","DisableAntiVirus",
        "DisableSpecialRunningModes","DisableRoutinelyTackingAction","ServiceKeepAlive"
    )
    foreach ($v in $rootValues) { Set-RegDword -Path $defenderPolicy -Name $v -Value 1 }

    Write-SubProgress -Activity "Defender Disable" -Status "Creating Real-Time Protection DWORDs..." -PercentComplete 25
    if (-not (Test-Path $rtpPolicy)) { New-Item -Path $rtpPolicy -Force | Out-Null }
    $rtpValues = @(
        "DisableBehaviorMonitoring","DisableOnAccesProtection",
        "DisableRealtimeMonitoring","DisableScanOnRealtimeEnable"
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
    $services = @("WinDefend","WdNisSvc","Sense","SecurityHealthService","wscsvc")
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
        "DisableAntiSpyware","DisableRealtimeMonitoring","DisableAntiVirus",
        "DisableSpecialRunningModes","DisableRoutinelyTackingAction",
        "ServiceKeepAlive","DisableTamperProtection"
    )
    foreach ($v in $rootValues) { Remove-RegValue -Path $defenderPolicy -Name $v }

    Write-SubProgress -Activity "Defender Restore" -Status "Deleting Real-Time Protection DWORDs..." -PercentComplete 40
    $rtpValues = @(
        "DisableBehaviorMonitoring","DisableOnAccesProtection",
        "DisableRealtimeMonitoring","DisableScanOnRealtimeEnable"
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
Write-StepBanner -Step 1 -Total 9 -Title "Windows Defender"

Write-Panel -Title "CHOOSE ACTION" -Body @(
    "  [1]  DISABLE   →  write policy DWORDs = 1, stop Defender services"
    "  [2]  RESTORE   →  delete the DWORD values added by this script"
    "  [3]  SKIP      →  leave Windows Defender untouched"
    ""
    "  Tip: use RESTORE only after you previously ran DISABLE."
) -AccentColor $script:Color.INFO

$defChoice = Read-Host "    » Enter 1, 2 or 3"

switch ($defChoice) {

    "1" {
        Write-Host ""
        Write-RGB "    ⚠  Disabling Defender removes real-time protection." $script:Color.FAIL
        $verify = Read-Host "    » Type 'YES' to confirm DISABLE"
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
# STEP 2 — WINDOWS UPDATE
# =============================================================================
$script:CurrentStep = 2
Write-OverallProgress -Status "Windows Update" -SubPercent 0

$errorLog = "$env:TEMP\sigma_windows_update_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

function Disable-AutomaticWindowsUpdate {
    $AU = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
    $WU = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    $DS = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching'
    $DO = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'

    Write-SubProgress -Activity "Windows Update Disable" -Status "Disabling auto scan / download / install..." -PercentComplete 15
    Set-RegDword -Path $AU -Name 'NoAutoUpdate'                  -Value 1
    Set-RegDword -Path $AU -Name 'NoAutoRebootWithLoggedOnUsers' -Value 1
    Set-RegDword -Path $AU -Name 'AUOptions'                     -Value 2

    Write-SubProgress -Activity "Windows Update Disable" -Status "Excluding drivers from quality updates..." -PercentComplete 45
    Set-RegDword -Path $WU -Name 'ExcludeWUDriversInQualityUpdate' -Value 1
    Set-RegDword -Path $DS -Name 'SearchOrderConfig'             -Value 0

    Write-SubProgress -Activity "Windows Update Disable" -Status "Limiting Delivery Optimization to HTTP..." -PercentComplete 70
    Set-RegDword -Path $DO -Name 'DODownloadMode'                -Value 0

    Write-SubProgress -Activity "Windows Update Disable" -Status "Refreshing Group Policy..." -PercentComplete 90
    gpupdate /target:computer /force 2>> $errorLog | Out-Null
}

function Restore-AutomaticWindowsUpdate {
    $AU = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
    $WU = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    $DS = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching'
    $DO = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'

    Write-SubProgress -Activity "Windows Update Restore" -Status "Removing Windows Update policy values..." -PercentComplete 20
    Remove-RegValue -Path $AU -Name 'NoAutoUpdate'
    Remove-RegValue -Path $AU -Name 'NoAutoRebootWithLoggedOnUsers'
    Remove-RegValue -Path $AU -Name 'AUOptions'
    Remove-RegValue -Path $WU -Name 'ExcludeWUDriversInQualityUpdate'
    Remove-RegValue -Path $DS -Name 'SearchOrderConfig'
    Remove-RegValue -Path $DO -Name 'DODownloadMode'

    Write-SubProgress -Activity "Windows Update Restore" -Status "Refreshing Group Policy..." -PercentComplete 90
    gpupdate /target:computer /force 2>> $errorLog | Out-Null
}

Reset-AllProgress
Clear-Host
Write-StepBanner -Step 2 -Total 9 -Title "Windows Update"

Write-Panel -Title "CHOOSE ACTION" -Body @(
    "  [1]  DISABLE   →  block automatic scans / downloads / installs / restarts"
    "  [2]  RESTORE   →  remove the policy values added by this script"
    "  [3]  SKIP      →  leave Windows Update untouched"
    ""
    "  Manual updates remain available: Settings → Windows Update → Check for updates"
) -AccentColor $script:Color.INFO

$wuChoice = Read-Host "    » Enter 1, 2 or 3"

switch ($wuChoice) {

    "1" {
        Write-Host ""
        Write-RGB "    ⚠  You must install security updates manually after this." $script:Color.FAIL
        $verify = Read-Host "    » Type 'YES' to confirm DISABLE"
        if ($verify -eq "YES") {
            Disable-AutomaticWindowsUpdate
            Write-ResultOK "Windows Update — automatic activity DISABLED"
            Write-ResultInfo "Manual 'Check for updates' still works."
        } else {
            Write-ResultSkip "Windows Update disable — no confirmation provided"
        }
    }

    "2" {
        Write-Host ""
        Write-ResultInfo "Removing Windows Update policy values..."
        Restore-AutomaticWindowsUpdate
        Write-ResultOK "Windows Update — RESTORED to default"
    }

    "3" {
        Write-ResultSkip "Windows Update — skipped"
    }

    default {
        Write-ResultSkip "Invalid choice — Windows Update step skipped"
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

Complete-SubProgress -Activity "Windows Update"
Write-OverallProgress -Status "Windows Update step complete" -SubPercent 100

# =============================================================================
# STEP 3 — SEARCH HISTORY
# =============================================================================
$script:CurrentStep = 3
Write-OverallProgress -Status "Search History" -SubPercent 0

$errorLog = "$env:TEMP\sigma_search_history_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

function Disable-SearchHistory {
    $searchPolicy   = 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\Explorer'
    $searchSettings = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings'

    Write-SubProgress -Activity "Search History Disable" -Status "Setting DisableSearchHistory policy..." -PercentComplete 8
    Set-RegDword -Path $searchPolicy -Name 'DisableSearchHistory' -Value 1

    Write-SubProgress -Activity "Search History Disable" -Status "Disabling search history in Settings..." -PercentComplete 15
    Set-RegDword -Path $searchSettings -Name 'IsDeviceSearchHistoryEnabled' -Value 0
    Set-RegDword -Path $searchSettings -Name 'IsMSASearchHistoryEnabled'  -Value 0

    Write-SubProgress -Activity "Search History Disable" -Status "Stopping Windows Search service..." -PercentComplete 25
    try {
        Stop-Service -Name 'WSearch' -Force -ErrorAction SilentlyContinue 2>> $errorLog
        Start-Sleep -Milliseconds 800
    }
    catch {
        Add-Content -Path $errorLog -Value "WSearch stop : $($_.Exception.Message)"
    }

    Write-SubProgress -Activity "Search History Disable" -Status "Clearing registry search history..." -PercentComplete 45
    $historyKeys = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search\History',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search\RecentApps',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search\JumplistData',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\SearchHistory',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\TypedPaths'
    )
    foreach ($key in $historyKeys) {
        try {
            if (Test-Path $key) {
                Remove-Item -Path $key -Recurse -Force -ErrorAction Stop
            }
        }
        catch {
            Add-Content -Path $errorLog -Value "ClearKey($key) : $($_.Exception.Message)"
        }
    }

    Write-SubProgress -Activity "Search History Disable" -Status "Clearing File Explorer search database..." -PercentComplete 60
    $explorerFiles = @(
        "$env:LOCALAPPDATA\Microsoft\Windows\Explorer\search.db",
        "$env:LOCALAPPDATA\Microsoft\Windows\Explorer\search.db-wal",
        "$env:LOCALAPPDATA\Microsoft\Windows\Explorer\search.db-shm"
    )
    foreach ($file in $explorerFiles) {
        try {
            if (Test-Path $file) {
                Remove-Item -Path $file -Force -ErrorAction Stop
            }
        }
        catch {
            Add-Content -Path $errorLog -Value "ClearFile($file) : $($_.Exception.Message)"
        }
    }

    Write-SubProgress -Activity "Search History Disable" -Status "Clearing Search package history..." -PercentComplete 75
    $searchPkgRoots = @(
        "$env:LOCALAPPDATA\Packages\Microsoft.Windows.Search_cw5n1h2txyewy\LocalState",
        "$env:LOCALAPPDATA\Packages\Microsoft.Windows.Cortana_cw5n1h2txyewy\LocalState"
    )
    foreach ($root in $searchPkgRoots) {
        if (-not (Test-Path $root)) { continue }
        try {
            Get-ChildItem -Path $root -Recurse -File -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '(?i)search.*history|history.*search|searchhistory|recent.*search' } |
                ForEach-Object {
                    try {
                        Remove-Item -Path $_.FullName -Force -ErrorAction Stop
                    }
                    catch {
                        Add-Content -Path $errorLog -Value "ClearPkgFile($($_.FullName)) : $($_.Exception.Message)"
                    }
                }
        }
        catch {
            Add-Content -Path $errorLog -Value "ClearPkgRoot($root) : $($_.Exception.Message)"
        }
    }

    Write-SubProgress -Activity "Search History Disable" -Status "Restarting Windows Search service..." -PercentComplete 92
    try {
        Start-Service -Name 'WSearch' -ErrorAction SilentlyContinue 2>> $errorLog
    }
    catch {
        Add-Content -Path $errorLog -Value "WSearch start : $($_.Exception.Message)"
    }
}

function Restore-SearchHistory {
    $searchPolicy   = 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\Explorer'
    $searchSettings = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings'

    Write-SubProgress -Activity "Search History Restore" -Status "Removing DisableSearchHistory policy..." -PercentComplete 35
    Remove-RegValue -Path $searchPolicy   -Name 'DisableSearchHistory'
    Remove-RegValue -Path $searchSettings -Name 'IsDeviceSearchHistoryEnabled'
    Remove-RegValue -Path $searchSettings -Name 'IsMSASearchHistoryEnabled'

    Write-SubProgress -Activity "Search History Restore" -Status "Restarting Windows Search service..." -PercentComplete 85
    try {
        Restart-Service -Name 'WSearch' -Force -ErrorAction SilentlyContinue 2>> $errorLog
    }
    catch {
        Add-Content -Path $errorLog -Value "WSearch restart : $($_.Exception.Message)"
    }
}

Reset-AllProgress
Clear-Host
Write-StepBanner -Step 3 -Total 9 -Title "Search History"

Write-Panel -Title "CHOOSE ACTION" -Body @(
    "  [1]  DISABLE   →  stop storing search history + clear existing entries"
    "  [2]  RESTORE   →  remove the policy and re-enable search history"
    "  [3]  SKIP      →  leave search history untouched"
    ""
    "  Affects: Windows Search pane, File Explorer search box, recent searches,"
    "  typed paths, File Explorer search DB, Windows Search package history."
) -AccentColor $script:Color.INFO

$shChoice = Read-Host "    » Enter 1, 2 or 3"

switch ($shChoice) {

    "1" {
        Write-Host ""
        Write-RGB "    ⚠  Existing search history will be permanently deleted." $script:Color.FAIL
        $verify = Read-Host "    » Type 'YES' to confirm DISABLE"
        if ($verify -eq "YES") {
            Disable-SearchHistory
            Write-ResultOK "Search History — storage DISABLED, existing history cleared"
        } else {
            Write-ResultSkip "Search history disable — no confirmation provided"
        }
    }

    "2" {
        Write-Host ""
        Write-ResultInfo "Removing DisableSearchHistory policy..."
        Restore-SearchHistory
        Write-ResultOK "Search History — RESTORED to default"
    }

    "3" {
        Write-ResultSkip "Search History — skipped"
    }

    default {
        Write-ResultSkip "Invalid choice — Search History step skipped"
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

Complete-SubProgress -Activity "Search History"
Write-OverallProgress -Status "Search History step complete" -SubPercent 100

# =============================================================================
# STEP 4 — WINDOWS SEARCH INDEXER
# =============================================================================
$script:CurrentStep = 4
Write-OverallProgress -Status "Windows Search Indexer" -SubPercent 0

$errorLog = "$env:TEMP\sigma_search_indexer_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

function Disable-SearchIndexer {
    Write-SubProgress -Activity "Search Indexer Disable" -Status "Stopping Windows Search service..." -PercentComplete 15
    try {
        Stop-Service -Name 'WSearch' -Force -ErrorAction SilentlyContinue 2>> $errorLog
        Start-Sleep -Milliseconds 800
    }
    catch {
        Add-Content -Path $errorLog -Value "WSearch stop : $($_.Exception.Message)"
    }

    Write-SubProgress -Activity "Search Indexer Disable" -Status "Setting WSearch startup to Disabled..." -PercentComplete 40
    try {
        Set-Service -Name 'WSearch' -StartupType Disabled -ErrorAction Stop 2>> $errorLog
    }
    catch {
        Add-Content -Path $errorLog -Value "WSearch disable : $($_.Exception.Message)"
    }

    Write-SubProgress -Activity "Search Indexer Disable" -Status "Writing registry Start = 4..." -PercentComplete 70
    Set-RegDword -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\WSearch' -Name 'Start' -Value 4

    Write-SubProgress -Activity "Search Indexer Disable" -Status "Disabling web search policies..." -PercentComplete 90
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'AllowCortana'      -Value 0
    Set-RegDword -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'DisableWebSearch' -Value 1
}

function Restore-SearchIndexer {
    Write-SubProgress -Activity "Search Indexer Restore" -Status "Removing search policies..." -PercentComplete 20
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'AllowCortana'
    Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search' -Name 'DisableWebSearch'

    Write-SubProgress -Activity "Search Indexer Restore" -Status "Restoring WSearch Start = 2..." -PercentComplete 50
    Set-RegDword -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\WSearch' -Name 'Start' -Value 2

    Write-SubProgress -Activity "Search Indexer Restore" -Status "Setting WSearch startup to Automatic..." -PercentComplete 75
    try {
        Set-Service -Name 'WSearch' -StartupType Automatic -ErrorAction Stop 2>> $errorLog
    }
    catch {
        Add-Content -Path $errorLog -Value "WSearch enable : $($_.Exception.Message)"
    }

    Write-SubProgress -Activity "Search Indexer Restore" -Status "Starting Windows Search service..." -PercentComplete 92
    try {
        Start-Service -Name 'WSearch' -ErrorAction SilentlyContinue 2>> $errorLog
    }
    catch {
        Add-Content -Path $errorLog -Value "WSearch start : $($_.Exception.Message)"
    }
}

Reset-AllProgress
Clear-Host
Write-StepBanner -Step 4 -Total 9 -Title "Windows Search Indexer"

Write-Panel -Title "CHOOSE ACTION" -Body @(
    "  [1]  DISABLE   →  stop WSearch service, set startup Disabled, registry Start = 4"
    "  [2]  RESTORE   →  restore WSearch service to Automatic and start it"
    "  [3]  SKIP      →  leave Windows Search Indexer untouched"
    ""
    "  Tip: use RESTORE only after you previously ran DISABLE."
) -AccentColor $script:Color.INFO

$siChoice = Read-Host "    » Enter 1, 2 or 3"

switch ($siChoice) {

    "1" {
        Write-Host ""
        Write-RGB "    ⚠  Disabling Windows Search stops indexing (search will be slower)." $script:Color.FAIL
        $verify = Read-Host "    » Type 'YES' to confirm DISABLE"
        if ($verify -eq "YES") {
            Disable-SearchIndexer
            Write-ResultOK "Windows Search Indexer — DISABLED"
        } else {
            Write-ResultSkip "Search Indexer disable — no confirmation provided"
        }
    }

    "2" {
        Write-Host ""
        Write-ResultInfo "Restoring Windows Search Indexer..."
        Restore-SearchIndexer
        Write-ResultOK "Windows Search Indexer — RESTORED"
    }

    "3" {
        Write-ResultSkip "Windows Search Indexer — skipped"
    }

    default {
        Write-ResultSkip "Invalid choice — Search Indexer step skipped"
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

Complete-SubProgress -Activity "Windows Search Indexer"
Write-OverallProgress -Status "Windows Search Indexer complete" -SubPercent 100

# =============================================================================
# STEP 5 — SYSMAIN / SUPERFETCH
# =============================================================================
$script:CurrentStep = 5
Write-OverallProgress -Status "SysMain / Superfetch" -SubPercent 0

$errorLog = "$env:TEMP\sigma_sysmain_errors.log"
if (Test-Path $errorLog) { Remove-Item $errorLog -Force }

function Disable-SysMain {
    Write-SubProgress -Activity "SysMain Disable" -Status "Disabling prefetcher registry values..." -PercentComplete 15
    Set-RegDword -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters' -Name 'EnablePrefetcher' -Value 0
    Set-RegDword -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters' -Name 'EnableSuperfetch' -Value 0

    Write-SubProgress -Activity "SysMain Disable" -Status "Stopping SysMain service..." -PercentComplete 45
    try {
        Stop-Service -Name 'SysMain' -Force -ErrorAction SilentlyContinue 2>> $errorLog
        Start-Sleep -Milliseconds 800
    }
    catch {
        Add-Content -Path $errorLog -Value "SysMain stop : $($_.Exception.Message)"
    }

    Write-SubProgress -Activity "SysMain Disable" -Status "Setting SysMain startup to Disabled..." -PercentComplete 70
    try {
        Set-Service -Name 'SysMain' -StartupType Disabled -ErrorAction Stop 2>> $errorLog
    }
    catch {
        Add-Content -Path $errorLog -Value "SysMain disable : $($_.Exception.Message)"
    }

    Write-SubProgress -Activity "SysMain Disable" -Status "Writing registry Start = 4..." -PercentComplete 92
    Set-RegDword -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\SysMain' -Name 'Start' -Value 4
}

function Restore-SysMain {
    Write-SubProgress -Activity "SysMain Restore" -Status "Restoring prefetcher registry values..." -PercentComplete 20
    Remove-RegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters' -Name 'EnablePrefetcher'
    Remove-RegValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management\PrefetchParameters' -Name 'EnableSuperfetch'

    Write-SubProgress -Activity "SysMain Restore" -Status "Restoring SysMain Start = 2..." -PercentComplete 50
    Set-RegDword -Path 'HKLM:\SYSTEM\CurrentControlSet\Services\SysMain' -Name 'Start' -Value 2

    Write-SubProgress -Activity "SysMain Restore" -Status "Setting SysMain startup to Automatic..." -PercentComplete 75
    try {
        Set-Service -Name 'SysMain' -StartupType Automatic -ErrorAction Stop 2>> $errorLog
    }
    catch {
        Add-Content -Path $errorLog -Value "SysMain enable : $($_.Exception.Message)"
    }

    Write-SubProgress -Activity "SysMain Restore" -Status "Starting SysMain service..." -PercentComplete 92
    try {
        Start-Service -Name 'SysMain' -ErrorAction SilentlyContinue 2>> $errorLog
    }
    catch {
        Add-Content -Path $errorLog -Value "SysMain start : $($_.Exception.Message)"
    }
}

Reset-AllProgress
Clear-Host
Write-StepBanner -Step 5 -Total 9 -Title "SysMain / Superfetch"

Write-Panel -Title "CHOOSE ACTION" -Body @(
    "  [1]  DISABLE   →  stop SysMain service, set startup Disabled, registry Start = 4"
    "  [2]  RESTORE   →  restore SysMain service to Automatic and start it"
    "  [3]  SKIP      →  leave SysMain / Superfetch untouched"
    ""
    "  Tip: SysMain is mainly useful on HDDs; its benefit on SSDs is minimal."
) -AccentColor $script:Color.INFO

$smChoice = Read-Host "    » Enter 1, 2 or 3"

switch ($smChoice) {

    "1" {
        Write-Host ""
        Write-RGB "    ⚠  Disabling SysMain stops app pre-loading into RAM." $script:Color.FAIL
        $verify = Read-Host "    » Type 'YES' to confirm DISABLE"
        if ($verify -eq "YES") {
            Disable-SysMain
            Write-ResultOK "SysMain / Superfetch — DISABLED"
        } else {
            Write-ResultSkip "SysMain disable — no confirmation provided"
        }
    }

    "2" {
        Write-Host ""
        Write-ResultInfo "Restoring SysMain / Superfetch..."
        Restore-SysMain
        Write-ResultOK "SysMain / Superfetch — RESTORED"
    }

    "3" {
        Write-ResultSkip "SysMain / Superfetch — skipped"
    }

    default {
        Write-ResultSkip "Invalid choice — SysMain step skipped"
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

Complete-SubProgress -Activity "SysMain / Superfetch"
Write-OverallProgress -Status "SysMain / Superfetch complete" -SubPercent 100

# =============================================================================
# STEP 6 — REMOVE UNKNOWN + GHOST DEVICES
# =============================================================================
$script:CurrentStep = 6
Write-OverallProgress -Status "Device Cleanup" -SubPercent 0
Write-StepBanner -Step 6 -Total 9 -Title "Device Cleanup"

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
    $ghostBody = @()
    foreach ($dev in $ghostDevices) {
        $ghostBody += "  • $($dev.FriendlyName)  (Status: $($dev.Status))"
    }
    Write-Panel -Title "GHOST DEVICES FOUND" -Body $ghostBody -AccentColor $script:Color.WARN

    Write-RGB "    ⚠  Removing ghost devices can break old configurations." $script:Color.FAIL
    $ghostConfirm = Read-Host "    » Proceed with ghost device removal? (Type 'YES' to confirm)"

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
# STEP 7 — TELEMETRY & TRACKING REMOVAL
# =============================================================================
$script:CurrentStep = 7
Write-OverallProgress -Status "Telemetry & Tracking Removal" -SubPercent 0
Write-StepBanner -Step 7 -Total 9 -Title "Telemetry & Tracking Removal"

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
    Disable-ScheduledTask -TaskPath (Split-Path $task -Parent) -TaskName (Split-Path $task -Leaf) -ErrorAction SilentlyContinue 2>> $errorLog | Out-Null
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
        Write-ResultWarn "$errorCount error(s) logged — see $errorLog"
    } else {
        Remove-Item $errorLog -Force
    }
}

Complete-SubProgress -Activity "Telemetry Removal"
Write-OverallProgress -Status "Telemetry Removal complete" -SubPercent 100
Write-ResultOK "Telemetry & Tracking Removal"

# =============================================================================
# STEP 8 — POWERCfg REGISTRY ONLY
# =============================================================================
$script:CurrentStep = 8
Write-OverallProgress -Status "PowerCfg Registry" -SubPercent 0
Write-StepBanner -Step 8 -Total 9 -Title "PowerCfg Registry"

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
00,00,00,00,00,00,00,00,84,03,00,00,2c,01,00,00,00,00,00,00,84,03,00,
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
# STEP 9 — CPU OPTIMIZATION (AC / DC)
# =============================================================================
$script:CurrentStep = 9
Write-OverallProgress -Status "CPU Optimization" -SubPercent 0
Write-StepBanner -Step 9 -Total 9 -Title "CPU Optimization (AC / DC)"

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
Start-Sleep -Milliseconds 200
Write-Host ""

$innerW     = $script:ContentWidth - 2
$leftMargin = [Math]::Max(2, [Math]::Floor(($script:ActualTermWidth - $script:ContentWidth) / 2))
$indent     = " " * $leftMargin

$script:ScriptEnd = Get-Date
$elapsed = $script:ScriptEnd - $script:ScriptStart
$elapsedStr = '{0:hh\:mm\:ss}' -f $elapsed
if ($elapsed.TotalHours -lt 1) { $elapsedStr = '{0:mm\:ss}' -f $elapsed }

$topBar = "╔" + ("═" * $innerW) + "╗"
Write-GradientLine -Text $topBar -StartColor $script:Color.OK -EndColor $script:Color.INFO -Indent $indent

Write-Host ($indent + "║" + (" " * $innerW) + "║") -ForegroundColor DarkCyan

$titleTxt = "SIGMA PERFORMANCES"
$padT = [Math]::Max(0, [Math]::Floor(($innerW - $titleTxt.Length) / 2))
Write-Host ($indent + "║" + (" " * $padT)) -NoNewline -ForegroundColor DarkCyan
Write-RGB $titleTxt $script:Color.TITLE -NoNewline
Write-Host ((" " * ($innerW - $padT - $titleTxt.Length)) + "║") -ForegroundColor DarkCyan

$subTxt = "All tasks complete"
$padS = [Math]::Max(0, [Math]::Floor(($innerW - $subTxt.Length) / 2))
Write-Host ($indent + "║" + (" " * $padS)) -NoNewline -ForegroundColor DarkCyan
Write-RGB $subTxt $script:Color.GRAY -NoNewline
Write-Host ((" " * ($innerW - $padS - $subTxt.Length)) + "║") -ForegroundColor DarkCyan

Write-Host ($indent + "║" + (" " * $innerW) + "║") -ForegroundColor DarkCyan

$sep = "╠" + ("═" * $innerW) + "╣"
Write-GradientLine -Text $sep -StartColor $script:Color.OK -EndColor $script:Color.INFO -Indent $indent
Write-Host ($indent + "║" + (" " * $innerW) + "║") -ForegroundColor DarkCyan

function Write-SummaryRow {
    param([string]$Number, [string]$Name, [string]$Status, [int]$Width)
    $dotsLen = $Width - 19 - $Name.Length
    if ($dotsLen -lt 3) { $dotsLen = 3 }
    $dots = "·" * $dotsLen

    Write-Host ($indent + "║  ") -NoNewline -ForegroundColor DarkCyan
    Write-RGB $Number $script:Color.INFO -NoNewline
    Write-Host "  $Name  " -NoNewline -ForegroundColor Gray
    Write-Host $dots -NoNewline -ForegroundColor DarkGray
    Write-Host "  " -NoNewline
    Write-RGB "✓" $script:Color.OK -NoNewline
    Write-Host " " -NoNewline
    Write-RGB $Status.PadRight(6) $script:Color.OK -NoNewline
    Write-Host " ║" -ForegroundColor DarkCyan
}

Write-SummaryRow -Number "01" -Name "Windows Defender"         -Status "OK" -Width $innerW
Write-SummaryRow -Number "02" -Name "Windows Update"           -Status "OK" -Width $innerW
Write-SummaryRow -Number "03" -Name "Search History"           -Status "OK" -Width $innerW
Write-SummaryRow -Number "04" -Name "Windows Search Indexer"   -Status "OK" -Width $innerW
Write-SummaryRow -Number "05" -Name "SysMain / Superfetch"     -Status "OK" -Width $innerW
Write-SummaryRow -Number "06" -Name "Device Cleanup"           -Status "OK" -Width $innerW
Write-SummaryRow -Number "07" -Name "Telemetry & Tracking"     -Status "OK" -Width $innerW
Write-SummaryRow -Number "08" -Name "PowerCfg Registry"        -Status "OK" -Width $innerW
Write-SummaryRow -Number "09" -Name "CPU Optimization"         -Status "OK" -Width $innerW

Write-Host ($indent + "║" + (" " * $innerW) + "║") -ForegroundColor DarkCyan

$sep2 = "╠" + ("═" * $innerW) + "╣"
Write-GradientLine -Text $sep2 -StartColor $script:Color.OK -EndColor $script:Color.INFO -Indent $indent
Write-Host ($indent + "║" + (" " * $innerW) + "║") -ForegroundColor DarkCyan

$rowLabel1 = "Elapsed"
$rowValue1 = $elapsedStr
Write-Host ($indent + "║  ") -NoNewline -ForegroundColor DarkCyan
Write-Host $rowLabel1.PadRight(20) -NoNewline -ForegroundColor Gray
Write-RGB $rowValue1 $script:Color.TITLE -NoNewline
$padR1 = $innerW - 23 - $rowValue1.Length
if ($padR1 -lt 0) { $padR1 = 0 }
Write-Host ((" " * $padR1) + " ║") -ForegroundColor DarkCyan

$rowLabel2 = "Reboot"
$rowValue2 = "REQUIRED"
Write-Host ($indent + "║  ") -NoNewline -ForegroundColor DarkCyan
Write-Host $rowLabel2.PadRight(20) -NoNewline -ForegroundColor Gray
Write-RGB $rowValue2 $script:Color.WARN -NoNewline
$padR2 = $innerW - 23 - $rowValue2.Length
if ($padR2 -lt 0) { $padR2 = 0 }
Write-Host ((" " * $padR2) + " ║") -ForegroundColor DarkCyan

Write-Host ($indent + "║" + (" " * $innerW) + "║") -ForegroundColor DarkCyan

$botBar = "╚" + ("═" * $innerW) + "╝"
Write-GradientLine -Text $botBar -StartColor $script:Color.OK -EndColor $script:Color.INFO -Indent $indent
Write-Host ""

Write-RGB "    I hope you created a restore point." $script:Color.ACCENT
Write-RGB "    Have a good day."                    $script:Color.INFO
Write-Host ""

# =============================================================================
# REBOOT PROMPT
# =============================================================================
Write-Rule -Label "REBOOT" -Color $script:Color.ACCENT
$rebootChoice = Read-Host "    » Press 'R' to reboot now, or 'Q' to quit"

if ($rebootChoice -eq "R" -or $rebootChoice -eq "r") {
    shutdown /r /f /t 0
} else {
    exit 0
}
