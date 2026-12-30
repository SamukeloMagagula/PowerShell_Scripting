# Get-ClusterHealth.ps1
# Failover Cluster node + resource + witness state.

function Get-ClusterHealth {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Command Get-Cluster -ErrorAction SilentlyContinue)) { return [PSCustomObject]@{ Error='FailoverClusters module not installed.' } }
        try {
            $c = Get-Cluster -ErrorAction Stop
            $nodes = Get-ClusterNode -ErrorAction SilentlyContinue
            $res   = Get-ClusterResource -ErrorAction SilentlyContinue
            $quorum= Get-ClusterQuorum -ErrorAction SilentlyContinue
            return [PSCustomObject]@{ Error=$null; Cluster=$c; Nodes=$nodes; Resources=$res; Quorum=$quorum }
        } catch { return [PSCustomObject]@{ Error=$_.Exception.Message } }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }
    if ($data.Error) { & $add 'Cluster' 'ERROR' $data.Error 'Collection'; return $results }

    & $add 'Cluster' 'INFO' $data.Cluster.Name 'Summary'
    foreach ($n in $data.Nodes) {
        $st = switch ($n.State) { 'Up' { 'OK' } 'Paused' { 'WARN' } default { 'FAIL' } }
        & $add "Node: $($n.Name)" $st $n.State 'Nodes'
    }
    foreach ($r in $data.Resources) {
        $st = switch ($r.State) { 'Online' { 'OK' } 'Offline' { 'WARN' } default { 'FAIL' } }
        & $add "Res: $($r.Name)" $st "$($r.State) on $($r.OwnerNode)" 'Resources'
    }
    if ($data.Quorum) { & $add 'Quorum witness' 'INFO' "$($data.Quorum.QuorumType) / $($data.Quorum.QuorumResource)" 'Quorum' }
    return $results
}
