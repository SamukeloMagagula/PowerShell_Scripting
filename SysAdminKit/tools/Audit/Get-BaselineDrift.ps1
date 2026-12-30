# Get-BaselineDrift.ps1
# Compare current ServerAudit output against a baseline JSON (produced by an
# earlier run). Reports added/removed/changed findings.

function Get-BaselineDrift {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$BaselinePath
    )

    $target = $TargetInfo.Target
    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if (-not (Test-Path $BaselinePath)) { & $add 'Baseline' 'ERROR' "File not found: $BaselinePath" 'Collection'; return $results }

    try {
        $baseline = Get-Content $BaselinePath -Raw | ConvertFrom-Json
    } catch { & $add 'Baseline' 'ERROR' "Failed to parse JSON: $($_.Exception.Message)" 'Collection'; return $results }

    # Run ServerAudit fresh
    $toolsRoot = Split-Path -Parent $PSScriptRoot
    . (Join-Path $toolsRoot 'Audit\Get-ServerAudit.ps1')
    $current = Get-ServerAudit -TargetInfo $TargetInfo

    $key = { param($r) "$($r.Category)|$($r.Name)" }
    $curMap  = @{}; foreach ($r in $current)             { $curMap[(& $key $r)] = $r }
    $baseMap = @{}; foreach ($r in $baseline.Results)    { $baseMap[(& $key $r)] = $r }

    $added   = $curMap.Keys  | Where-Object { -not $baseMap.ContainsKey($_) }
    $removed = $baseMap.Keys | Where-Object { -not $curMap.ContainsKey($_) }
    $changed = $curMap.Keys  | Where-Object { $baseMap.ContainsKey($_) -and ($baseMap[$_].Status -ne $curMap[$_].Status -or $baseMap[$_].Notes -ne $curMap[$_].Notes) }

    & $add 'Added since baseline'   $(if ($added.Count   -gt 0) { 'WARN' } else { 'OK' }) "$($added.Count) new findings"   'Drift'
    & $add 'Removed since baseline' $(if ($removed.Count -gt 0) { 'WARN' } else { 'OK' }) "$($removed.Count) findings gone" 'Drift'
    & $add 'Changed since baseline' $(if ($changed.Count -gt 0) { 'WARN' } else { 'OK' }) "$($changed.Count) findings changed" 'Drift'

    foreach ($k in $added)   { $r = $curMap[$k];  & $add $r.Name 'WARN' "ADDED: $($r.Status) - $($r.Notes)" $r.Category }
    foreach ($k in $removed) { $r = $baseMap[$k]; & $add $r.Name 'WARN' "REMOVED (was $($r.Status))"        $r.Category }
    foreach ($k in $changed) {
        $o = $baseMap[$k]; $n = $curMap[$k]
        & $add $n.Name 'WARN' "$($o.Status) -> $($n.Status): $($n.Notes)" $n.Category
    }
    return $results
}
