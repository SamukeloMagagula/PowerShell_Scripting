# Get-DHCPScopeHealth.ps1
# DHCP scopes with lease utilization %. Flags near-full scopes.

function Get-DHCPScopeHealth {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$WarnPct = 80,
        [int]$FailPct = 95
    )

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Command Get-DhcpServerv4Scope -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error='DHCP module not present or not a DHCP server.'; Rows=@() }
        }
        try {
            $rows = Get-DhcpServerv4Scope -ErrorAction Stop | ForEach-Object {
                $stat = Get-DhcpServerv4ScopeStatistics -ScopeId $_.ScopeId -ErrorAction SilentlyContinue
                [PSCustomObject]@{
                    ScopeId    = $_.ScopeId
                    Name       = $_.Name
                    State      = $_.State
                    StartRange = $_.StartRange
                    EndRange   = $_.EndRange
                    InUse      = $stat.InUse
                    Free       = $stat.Free
                    Reserved   = $stat.Reserved
                    PercentInUse = $stat.PercentageInUse
                }
            }
            return [PSCustomObject]@{ Error=$null; Rows=$rows }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'DHCP scopes' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($r in $data.Rows) {
        $st = if ($r.State -ne 'Active') { 'WARN' }
              elseif ($r.PercentInUse -ge $FailPct) { 'FAIL' }
              elseif ($r.PercentInUse -ge $WarnPct) { 'WARN' }
              else { 'OK' }
        & $add "$($r.ScopeId) ($($r.Name))" $st "$($r.State) $($r.PercentInUse)% in use ($($r.InUse)/$($r.InUse+$r.Free)), range $($r.StartRange)-$($r.EndRange)" 'Scopes'
    }
    return $results
}
