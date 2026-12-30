# Get-RDSSessionHosts.ps1
# RDS session collection state, session count, drain mode.

function Get-RDSSessionHosts {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Command Get-RDSessionHost -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error='RDS cmdlets not available. Run on a Connection Broker.'; Rows=@() }
        }
        try {
            $hosts = Get-RDSessionHost -ErrorAction Stop
            $rows = foreach ($h in $hosts) {
                $sessions = Get-RDUserSession -CollectionName $h.CollectionName -ErrorAction SilentlyContinue |
                    Where-Object { $_.HostServer -eq $h.SessionHost }
                [PSCustomObject]@{
                    Host        = $h.SessionHost
                    Collection  = $h.CollectionName
                    NewConnections = $h.NewConnectionAllowed
                    Sessions    = @($sessions).Count
                    Active      = @($sessions | Where-Object SessionState -eq 'STATE_ACTIVE').Count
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

    if ($data.Error) { & $add 'RDS hosts' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($r in $data.Rows) {
        $st = if ($r.NewConnections -eq 'Yes') { 'OK' } else { 'WARN' }
        & $add $r.Host $st "Collection=$($r.Collection) Sessions=$($r.Sessions) (Active=$($r.Active)) NewConnections=$($r.NewConnections)" 'Hosts'
    }
    return $results
}
