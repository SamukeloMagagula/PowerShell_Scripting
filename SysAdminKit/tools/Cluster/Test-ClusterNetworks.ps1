# Test-ClusterNetworks.ps1
# Cluster network state + per-node heartbeat.

function Test-ClusterNetworks {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Command Get-ClusterNetwork -ErrorAction SilentlyContinue)) { return [PSCustomObject]@{ Error='FailoverClusters module not installed.' } }
        try {
            $nets = Get-ClusterNetwork -ErrorAction Stop | Select-Object Name, State, Role, Address, AddressMask
            $ifaces = Get-ClusterNetworkInterface -ErrorAction SilentlyContinue |
                Select-Object Name, Node, Network, State, Address
            return [PSCustomObject]@{ Error=$null; Nets=$nets; Interfaces=$ifaces }
        } catch { return [PSCustomObject]@{ Error=$_.Exception.Message } }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }
    if ($data.Error) { & $add 'Cluster networks' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($n in $data.Nets) {
        $st = switch ($n.State) { 'Up' { 'OK' } default { 'WARN' } }
        & $add "Net: $($n.Name)" $st "$($n.State) Role=$($n.Role) $($n.Address)/$($n.AddressMask)" 'Networks'
    }
    foreach ($i in $data.Interfaces) {
        $st = switch ($i.State) { 'Up' { 'OK' } default { 'FAIL' } }
        & $add "If: $($i.Node)/$($i.Name)" $st "$($i.State) Addr=$($i.Address) Net=$($i.Network)" 'Interfaces'
    }
    return $results
}
