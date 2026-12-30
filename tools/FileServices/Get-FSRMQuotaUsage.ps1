# Get-FSRMQuotaUsage.ps1
# File Server Resource Manager quota status + usage %. Flags quotas over the
# usage thresholds so a service desk can see "folder X is 92% of its quota".
#
# Needs FSRM feature installed on the target (Install-WindowsFeature FS-Resource-Manager).

function Get-FSRMQuotaUsage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$WarnPct = 80,
        [int]$FailPct = 95
    )

    $target = $TargetInfo.Target

    $block = {
        param($WarnPct, $FailPct)
        if (-not (Get-Command Get-FsrmQuota -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error = "FSRM cmdlets not available. Install feature: FS-Resource-Manager."; Rows = @() }
        }
        try {
            $rows = Get-FsrmQuota -ErrorAction Stop | ForEach-Object {
                $pct = if ($_.Size -gt 0) { [math]::Round(($_.Usage / $_.Size) * 100, 1) } else { 0 }
                [PSCustomObject]@{
                    Path      = $_.Path
                    SizeGB    = [math]::Round($_.Size  / 1GB, 2)
                    UsedGB    = [math]::Round($_.Usage / 1GB, 2)
                    UsedPct   = $pct
                    Template  = $_.Template
                    SoftLimit = $_.SoftLimit
                    Disabled  = $_.Disabled
                }
            }
            return [PSCustomObject]@{ Error = $null; Rows = $rows }
        } catch {
            return [PSCustomObject]@{ Error = $_.Exception.Message; Rows = @() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $WarnPct, $FailPct

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) {
        & $add 'FSRM quotas' 'ERROR' $data.Error 'Collection'
        return $results
    }

    if (-not $data.Rows -or @($data.Rows).Count -eq 0) {
        & $add 'FSRM quotas' 'INFO' 'No quotas configured on this server.' 'Summary'
        return $results
    }

    & $add 'FSRM quotas' 'INFO' "$(@($data.Rows).Count) quotas configured" 'Summary'

    foreach ($r in $data.Rows) {
        if ($r.Disabled) {
            & $add $r.Path 'INFO' "Disabled quota ($($r.UsedGB) / $($r.SizeGB) GB)" 'Quotas'
            continue
        }
        $st = if ($r.UsedPct -ge $FailPct) { 'FAIL' }
              elseif ($r.UsedPct -ge $WarnPct) { 'WARN' }
              else { 'OK' }
        $limitKind = if ($r.SoftLimit) { 'soft' } else { 'hard' }
        & $add $r.Path $st ("{0}% used ({1} / {2} GB, {3} limit, template '{4}')" -f $r.UsedPct, $r.UsedGB, $r.SizeGB, $limitKind, $r.Template) 'Quotas'
    }

    return $results
}
