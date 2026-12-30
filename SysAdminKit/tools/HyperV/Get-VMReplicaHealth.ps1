# Get-VMReplicaHealth.ps1
# VM replication health across all VMs on this host.

function Get-VMReplicaHealth {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Command Get-VMReplication -ErrorAction SilentlyContinue)) { return [PSCustomObject]@{ Error='Hyper-V module not installed.'; Rows=@() } }
        try {
            $rows = Get-VMReplication -ErrorAction SilentlyContinue |
                Select-Object Name, State, Mode, FrequencySec, Health, ReplicationServer,
                              LastReplicationTime, LastReplicationType, PendingReplicationSize
            return [PSCustomObject]@{ Error=$null; Rows=$rows }
        } catch { return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() } }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }
    if ($data.Error) { & $add 'Replication' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($r in $data.Rows) {
        $st = switch ($r.Health) { 'Normal' { 'OK' } 'Warning' { 'WARN' } 'Critical' { 'FAIL' } default { 'WARN' } }
        & $add $r.Name $st "Health=$($r.Health) State=$($r.State) Replica=$($r.ReplicationServer) LastRepl=$($r.LastReplicationTime)" 'Replication'
    }
    return $results
}
