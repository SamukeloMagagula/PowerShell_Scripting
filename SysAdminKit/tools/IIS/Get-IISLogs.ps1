# Get-IISLogs.ps1
# Tail / search W3SVC logs for a site. Scope is limited to recent files to stay fast.

function Get-IISLogs {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Site,
        [string]$Filter,
        [int]$Lines = 50
    )

    $target = $TargetInfo.Target

    $block = {
        param($Site, $Filter, $Lines)
        if (-not (Get-Module -ListAvailable WebAdministration)) {
            return [PSCustomObject]@{ Error='WebAdministration not available.'; Lines=@() }
        }
        Import-Module WebAdministration -ErrorAction SilentlyContinue
        try {
            $s = Get-Website -Name $Site -ErrorAction Stop
            $logDir = $s.LogFile.Directory -replace '%SystemDrive%', $env:SystemDrive
            $logDir = Join-Path $logDir "W3SVC$($s.Id)"
            if (-not (Test-Path $logDir)) { return [PSCustomObject]@{ Error="Log directory not found: $logDir"; Lines=@() } }

            $latest = Get-ChildItem $logDir -Filter *.log -ErrorAction SilentlyContinue |
                Sort-Object LastWriteTime -Descending | Select-Object -First 2
            if (-not $latest) { return [PSCustomObject]@{ Error="No logs in $logDir"; Lines=@() } }

            $all = foreach ($f in $latest) { Get-Content $f.FullName -Tail ($Lines * 4) }
            if ($Filter) { $all = $all | Where-Object { $_ -match $Filter } }
            return [PSCustomObject]@{ Error=$null; LogDir=$logDir; Lines=($all | Select-Object -Last $Lines) }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Lines=@() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Site, $Filter, $Lines

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'IIS logs' 'ERROR' $data.Error 'Collection'; return $results }

    & $add "Site $Site" 'INFO' "Reading from $($data.LogDir)" 'Summary'
    foreach ($ln in $data.Lines) { & $add '.' 'INFO' $ln 'Log' }
    return $results
}
