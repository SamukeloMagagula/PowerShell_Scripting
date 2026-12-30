# SysAdminKit.psm1
# Shared helpers: result objects, logging, remoting, HTML/JSON reports.
# Imported by Invoke-SysAdmin.ps1 and every tools/*.ps1.

#region Defaults

$script:SysAdminKitVersion = '1.0.0'

$script:Defaults = [PSCustomObject]@{
    MinFreeDiskGB        = 20
    MaxUptimeHoursWarn   = 168          # 1 week
    MinFreeMemoryPercent = 15
    PingTimeoutMs        = 1500
    WinRmTimeoutSec      = 10
    EventLookbackHours   = 24
    MaxEventsPerCategory = 25
    ReportRoot           = Join-Path $env:USERPROFILE 'Documents\SysAdminKit\Reports'
}

if (-not (Test-Path $script:Defaults.ReportRoot)) {
    New-Item -ItemType Directory -Path $script:Defaults.ReportRoot -Force | Out-Null
}

#endregion

#region Result factory

function New-SysAdminResult {
    <#
    .SYNOPSIS
        Build a result row consumed by the report writer.
    .PARAMETER Status
        OK | WARN | FAIL | ERROR | INFO
    #>
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][ValidateSet('OK','WARN','FAIL','ERROR','INFO')][string]$Status,
        [string]$Notes = '-',
        [string]$Category = 'General',
        [string]$Target = $env:COMPUTERNAME
    )
    [PSCustomObject]@{
        Timestamp = Get-Date
        Target    = $Target
        Category  = $Category
        Name      = $Name
        Status    = $Status
        Notes     = if ([string]::IsNullOrWhiteSpace($Notes)) { '-' } else { $Notes }
    }
}

function Get-SysAdminColor {
    param([string]$Status)
    switch ($Status) {
        'OK'    { '#28a745' }
        'FAIL'  { '#dc3545' }
        'ERROR' { '#fd7e14' }
        'WARN'  { '#ffc107' }
        'INFO'  { '#007bff' }
        default { '#6c757d' }
    }
}

#endregion

#region Logging

function Write-SysAdminLog {
    param(
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet('INFO','WARN','ERROR','DEBUG')][string]$Level = 'INFO'
    )
    $color = switch ($Level) {
        'WARN'  { 'Yellow' }
        'ERROR' { 'Red' }
        'DEBUG' { 'DarkGray' }
        default { 'Cyan' }
    }
    $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    Write-Host "[$stamp] [$Level] $Message" -ForegroundColor $color
}

#endregion

#region Target probing & remoting

function Test-SysAdminTarget {
    <#
    .SYNOPSIS
        Fast reachability check before expensive work. Returns a result object
        describing ping + WinRM state. Does not throw.
    #>
    param(
        [Parameter(Mandatory)][string]$Target,
        [int]$PingTimeoutMs = $script:Defaults.PingTimeoutMs
    )

    $isLocal = @(
        $env:COMPUTERNAME, 'localhost', '127.0.0.1', '.', '::1'
    ) -contains $Target

    if ($isLocal) {
        return [PSCustomObject]@{
            Target     = $Target
            IsLocal    = $true
            Reachable  = $true
            WinRm      = $true
            SessionArg = @{}  # Invoke-Command locally
        }
    }

    # ICMP
    $reachable = $false
    try {
        $ping = New-Object System.Net.NetworkInformation.Ping
        $reply = $ping.Send($Target, $PingTimeoutMs)
        $reachable = ($reply.Status -eq 'Success')
    } catch {
        $reachable = $false
    }

    # WinRM — only probe if ICMP OK (keep it fast)
    $winRm = $false
    if ($reachable) {
        try {
            $null = Test-WSMan -ComputerName $Target -ErrorAction Stop
            $winRm = $true
        } catch {
            $winRm = $false
        }
    }

    [PSCustomObject]@{
        Target     = $Target
        IsLocal    = $false
        Reachable  = $reachable
        WinRm      = $winRm
        SessionArg = @{ ComputerName = $Target }
    }
}

function Invoke-SysAdminRemote {
    <#
    .SYNOPSIS
        Run a scriptblock against a target, local or remote.
        Local: executes in-process. Remote: Invoke-Command via WinRM.
        Errors are returned as a result object, never rethrown.
    .PARAMETER TargetInfo
        Output of Test-SysAdminTarget.
    #>
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][scriptblock]$ScriptBlock,
        [object[]]$ArgumentList = @()
    )

    if (-not $TargetInfo.Reachable) {
        throw "Target $($TargetInfo.Target) is not reachable (ICMP failed)."
    }
    if (-not $TargetInfo.IsLocal -and -not $TargetInfo.WinRm) {
        throw "Target $($TargetInfo.Target) is reachable but WinRM is not responding. Enable PS Remoting on the server (Enable-PSRemoting -Force)."
    }

    if ($TargetInfo.IsLocal) {
        & $ScriptBlock @ArgumentList
    } else {
        Invoke-Command -ComputerName $TargetInfo.Target `
                       -ScriptBlock $ScriptBlock `
                       -ArgumentList $ArgumentList `
                       -ErrorAction Stop
    }
}

#endregion

#region HTML encoding + report

function ConvertTo-SysAdminHtmlSafe {
    param($Value)
    if ($null -eq $Value) { return '-' }
    return ($Value.ToString() `
        -replace '&', '&amp;' `
        -replace '<', '&lt;' `
        -replace '>', '&gt;' `
        -replace '"', '&quot;' `
        -replace "'", '&#39;')
}

function New-SysAdminReport {
    <#
    .SYNOPSIS
        Render results to HTML + JSON on disk. Returns a report descriptor.
    #>
    param(
        [Parameter(Mandatory)][string]$Action,
        [Parameter(Mandatory)][string]$Target,
        [AllowNull()][AllowEmptyCollection()]
        [object[]]$Results,
        [string]$Ticket,
        [string]$User,
        [datetime]$StartTime = (Get-Date),
        [switch]$OpenInBrowser
    )
    if ($null -eq $Results) {
        $Results = @(New-SysAdminResult -Name 'No results' -Status 'WARN' -Notes 'Tool returned nothing (likely a module/feature missing on target).' -Category 'Collection' -Target $Target)
    }

    $timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $safeTarget = ($Target -replace '[^A-Za-z0-9._-]', '_')
    $tag = if ($Ticket) { "$Ticket" + '_' } else { '' }
    $base = Join-Path $script:Defaults.ReportRoot "${tag}${Action}_${safeTarget}_${timestamp}"
    $jsonPath = "$base.json"
    $htmlPath = "$base.html"

    # Summary counts — @() wrap so a single or zero match still has .Count
    $summary = @{
        OK    = @($Results | Where-Object Status -eq 'OK').Count
        WARN  = @($Results | Where-Object Status -eq 'WARN').Count
        FAIL  = @($Results | Where-Object Status -eq 'FAIL').Count
        ERROR = @($Results | Where-Object Status -eq 'ERROR').Count
        INFO  = @($Results | Where-Object Status -eq 'INFO').Count
    }

    $jsonPayload = [PSCustomObject]@{
        ToolkitVersion = $script:SysAdminKitVersion
        Action         = $Action
        Target         = $Target
        Ticket         = $Ticket
        User           = $User
        RanAs          = "$env:USERDOMAIN\$env:USERNAME"
        FromHost       = $env:COMPUTERNAME
        StartTime      = $StartTime
        EndTime        = Get-Date
        DurationSec    = [math]::Round(((Get-Date) - $StartTime).TotalSeconds, 2)
        Summary        = $summary
        Results        = $Results
    }

    $jsonPayload | ConvertTo-Json -Depth 6 | Out-File -FilePath $jsonPath -Encoding utf8

    # Sort: FAIL > WARN > ERROR > OK > INFO, then category, then name
    $order = @{ FAIL = 0; WARN = 1; ERROR = 2; OK = 3; INFO = 4 }
    $sorted = $Results | Sort-Object @{ Expression = { $order[$_.Status] } }, Category, Name
    $grouped = $sorted | Group-Object Category

    $tiles = @('OK','WARN','FAIL','ERROR','INFO') | ForEach-Object {
        $s = $_
        "<div class='tile' style='background:$(Get-SysAdminColor $s)'><div class='num'>$($summary[$s])</div><div class='lbl'>$s</div></div>"
    }

    $sections = foreach ($g in $grouped) {
        $rows = foreach ($r in $g.Group) {
            $c = Get-SysAdminColor $r.Status
            "<tr><td>$(ConvertTo-SysAdminHtmlSafe $r.Name)</td><td><span class='badge' style='background:$c'>$(ConvertTo-SysAdminHtmlSafe $r.Status)</span></td><td>$(ConvertTo-SysAdminHtmlSafe $r.Notes)</td></tr>"
        }
        @"
<details open>
  <summary><strong>$(ConvertTo-SysAdminHtmlSafe $g.Name)</strong> <span class='muted'>($($g.Count) checks)</span></summary>
  <table>
    <thead><tr><th>Check</th><th>Status</th><th>Details</th></tr></thead>
    <tbody>
$($rows -join "`n")
    </tbody>
  </table>
</details>
"@
    }

    $metaBits = @()
    $metaBits += "<strong>$(ConvertTo-SysAdminHtmlSafe $Target)</strong>"
    if ($Ticket) { $metaBits += "Ticket: <strong>$(ConvertTo-SysAdminHtmlSafe $Ticket)</strong>" }
    if ($User)   { $metaBits += "Subject user: <strong>$(ConvertTo-SysAdminHtmlSafe $User)</strong>" }
    $metaBits += "Run by: $(ConvertTo-SysAdminHtmlSafe "$env:USERDOMAIN\$env:USERNAME")"
    $metaBits += "From: $(ConvertTo-SysAdminHtmlSafe $env:COMPUTERNAME)"
    $metaBits += "Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"

    $html = @"
<!DOCTYPE html>
<html>
<head>
<meta charset='UTF-8'>
<title>SysAdminKit $Action - $(ConvertTo-SysAdminHtmlSafe $Target)</title>
<style>
 body { font-family: -apple-system, 'Segoe UI', Arial, sans-serif; background:#f4f6f8; padding:28px; color:#222; }
 h1 { margin:0 0 6px 0; }
 .meta { color:#555; margin-bottom:22px; font-size:13px; }
 .meta .sep { color:#bbb; margin:0 6px; }
 .summary { display:flex; gap:12px; margin-bottom:24px; flex-wrap:wrap; }
 .tile { color:white; padding:16px 22px; border-radius:8px; min-width:92px; text-align:center; box-shadow:0 2px 4px rgba(0,0,0,0.1); }
 .tile .num { font-size:28px; font-weight:700; }
 .tile .lbl { font-size:12px; opacity:0.92; letter-spacing:0.5px; }
 details { background:white; margin-bottom:12px; border-radius:8px; padding:12px 16px; box-shadow:0 1px 3px rgba(0,0,0,0.08); }
 summary { cursor:pointer; padding:4px; font-size:15px; }
 .muted { color:#888; font-weight:normal; font-size:12px; }
 table { width:100%; border-collapse:collapse; margin-top:8px; }
 th, td { padding:8px 10px; border-bottom:1px solid #eee; text-align:left; vertical-align:top; }
 thead th { background:#343a40; color:white; }
 tbody tr:hover { background:#fafafa; }
 .badge { color:white; padding:3px 9px; border-radius:4px; font-size:11px; font-weight:700; letter-spacing:0.5px; }
 footer { margin-top:28px; color:#888; font-size:11px; text-align:center; }
 code { background:#eef; padding:1px 4px; border-radius:3px; }
</style>
</head>
<body>
<h1>SysAdminKit &middot; $Action</h1>
<div class='meta'>$($metaBits -join "<span class='sep'>&middot;</span>")</div>

<div class='summary'>
$($tiles -join "`n")
</div>

$($sections -join "`n")

<footer>
  SysAdminKit v$script:SysAdminKitVersion &middot;
  Completed in $($jsonPayload.DurationSec)s &middot;
  JSON: <code>$(ConvertTo-SysAdminHtmlSafe $jsonPath)</code>
</footer>
</body>
</html>
"@

    $html | Out-File -FilePath $htmlPath -Encoding utf8

    $report = [PSCustomObject]@{
        JsonPath = $jsonPath
        HtmlPath = $htmlPath
        Summary  = $summary
    }

    if ($OpenInBrowser) {
        Start-Process $htmlPath
    }

    return $report
}

#endregion

#region Admin check

function Test-SysAdminElevated {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $p  = [Security.Principal.WindowsPrincipal]$id
        return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch {
        return $false
    }
}

function Test-SysAdminADAvailable {
    return [bool](Get-Module -ListAvailable -Name ActiveDirectory)
}

#endregion

Export-ModuleMember -Function `
    New-SysAdminResult, Get-SysAdminColor, Write-SysAdminLog, `
    Test-SysAdminTarget, Invoke-SysAdminRemote, `
    ConvertTo-SysAdminHtmlSafe, New-SysAdminReport, `
    Test-SysAdminElevated, Test-SysAdminADAvailable `
    -Variable Defaults
