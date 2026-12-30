# Get-SQLJobFailures.ps1
# Recent failed SQL Agent jobs via sysjobhistory query.

function Get-SQLJobFailures {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Server,
        [int]$Days = 7
    )

    $target = $TargetInfo.Target

    $block = {
        param($Server, $Days)
        $cs = "Server=$Server;Database=msdb;Integrated Security=True;Connection Timeout=5"
        $sql = @"
SELECT TOP 100 j.name AS JobName, h.step_name, h.run_date, h.run_time, h.message
FROM sysjobs j JOIN sysjobhistory h ON j.job_id = h.job_id
WHERE h.run_status = 0
  AND msdb.dbo.agent_datetime(h.run_date, h.run_time) >= DATEADD(day, -$Days, GETDATE())
ORDER BY h.run_date DESC, h.run_time DESC
"@
        $rows = New-Object System.Collections.Generic.List[object]
        $conn = New-Object System.Data.SqlClient.SqlConnection $cs
        try {
            $conn.Open()
            $cmd = $conn.CreateCommand(); $cmd.CommandText = $sql
            $rdr = $cmd.ExecuteReader()
            while ($rdr.Read()) {
                $rows.Add([PSCustomObject]@{
                    JobName = $rdr['JobName']
                    Step    = $rdr['step_name']
                    Date    = $rdr['run_date']
                    Time    = $rdr['run_time']
                    Message = ($rdr['message'] -replace '\s+', ' ')
                })
            }
            return [PSCustomObject]@{ Error=$null; Rows=$rows }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() }
        } finally {
            try { $conn.Close() } catch {}
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Server, $Days

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'SQL jobs' 'ERROR' $data.Error 'Collection'; return $results }

    & $add "Failed jobs (${Days}d)" $(if (@($data.Rows).Count -eq 0) { 'OK' } else { 'FAIL' }) "$(@($data.Rows).Count) failures" 'Summary'
    foreach ($r in $data.Rows) {
        & $add "$($r.JobName) / $($r.Step)" 'FAIL' "Date=$($r.Date) Time=$($r.Time) Msg=$($r.Message.Substring(0, [math]::Min(220, $r.Message.Length)))" 'Failures'
    }
    return $results
}
