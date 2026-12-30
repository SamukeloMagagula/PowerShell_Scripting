# Get-ReplicationStatus.ps1
# repadmin /showrepl wrapper — replication partners + last success/failure.

function Get-ReplicationStatus {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Command Get-ADReplicationPartnerMetadata -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error='AD cmdlets not available.'; Rows=@() }
        }
        try {
            $rows = Get-ADReplicationPartnerMetadata -Target $env:COMPUTERNAME -Scope Server -ErrorAction Stop |
                Select-Object Partner, LastReplicationAttempt, LastReplicationSuccess, ConsecutiveReplicationFailures, LastReplicationResult
            return [PSCustomObject]@{ Error=$null; Rows=$rows }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'AD replication' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($r in $data.Rows) {
        $st = if ($r.ConsecutiveReplicationFailures -gt 0) { 'FAIL' } else { 'OK' }
        & $add $r.Partner $st "LastSuccess=$($r.LastReplicationSuccess) Fails=$($r.ConsecutiveReplicationFailures) Result=$($r.LastReplicationResult)" 'Partners'
    }
    return $results
}
