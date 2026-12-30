# Test-DHCPFailover.ps1
# DHCP failover relationship state + partner server reachability.

function Test-DHCPFailover {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Command Get-DhcpServerv4Failover -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error='DHCP module not present.'; Rows=@() }
        }
        try {
            $rels = Get-DhcpServerv4Failover -ErrorAction Stop
            $rows = foreach ($r in $rels) {
                $ping = $false
                try { $ping = (New-Object System.Net.NetworkInformation.Ping).Send($r.PartnerServer, 1500).Status -eq 'Success' } catch {}
                [PSCustomObject]@{
                    Name    = $r.Name
                    Mode    = $r.Mode
                    State   = $r.State
                    Partner = $r.PartnerServer
                    Reach   = $ping
                    ScopeCount = @($r.ScopeId).Count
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

    if ($data.Error) { & $add 'DHCP failover' 'ERROR' $data.Error 'Collection'; return $results }

    if (@($data.Rows).Count -eq 0) { & $add 'DHCP failover' 'INFO' 'No failover relationships configured.' 'Summary' }

    foreach ($r in $data.Rows) {
        $st = if ($r.State -eq 'Normal' -and $r.Reach) { 'OK' } elseif ($r.State -eq 'Normal') { 'WARN' } else { 'FAIL' }
        & $add $r.Name $st "Mode=$($r.Mode) State=$($r.State) Partner=$($r.Partner) Reach=$($r.Reach) Scopes=$($r.ScopeCount)" 'Relationships'
    }
    return $results
}
