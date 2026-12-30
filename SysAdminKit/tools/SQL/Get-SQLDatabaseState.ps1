# Get-SQLDatabaseState.ps1
# Databases not ONLINE (suspect, offline, recovery, restoring, etc.).

function Get-SQLDatabaseState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Server
    )

    $target = $TargetInfo.Target

    $block = {
        param($Server)
        $cs = "Server=$Server;Database=master;Integrated Security=True;Connection Timeout=5"
        $sql = @"
SELECT name, state_desc, recovery_model_desc, is_read_only, is_in_standby,
       (SELECT MAX(backup_finish_date) FROM msdb.dbo.backupset WHERE database_name = d.name AND type='D') AS LastFullBackup
FROM sys.databases d
ORDER BY name
"@
        $rows = New-Object System.Collections.Generic.List[object]
        $conn = New-Object System.Data.SqlClient.SqlConnection $cs
        try {
            $conn.Open()
            $cmd = $conn.CreateCommand(); $cmd.CommandText = $sql
            $rdr = $cmd.ExecuteReader()
            while ($rdr.Read()) {
                $rows.Add([PSCustomObject]@{
                    Name     = $rdr['name']
                    State    = $rdr['state_desc']
                    Recovery = $rdr['recovery_model_desc']
                    ReadOnly = [bool]$rdr['is_read_only']
                    LastFull = if ($rdr['LastFullBackup'] -is [DBNull]) { $null } else { $rdr['LastFullBackup'] }
                })
            }
            return [PSCustomObject]@{ Error=$null; Rows=$rows }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() }
        } finally {
            try { $conn.Close() } catch {}
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Server

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'SQL databases' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($r in $data.Rows) {
        $st = switch ($r.State) { 'ONLINE' { 'OK' } 'OFFLINE' { 'WARN' } default { 'FAIL' } }
        $backupNote = if ($r.LastFull) {
            $age = [int]((Get-Date) - $r.LastFull).TotalDays
            "LastFull=$($r.LastFull) ($age d ago)"
        } else { 'No full backup recorded' }
        & $add $r.Name $st "$($r.State) Recovery=$($r.Recovery) $backupNote" 'Databases'
    }
    return $results
}
