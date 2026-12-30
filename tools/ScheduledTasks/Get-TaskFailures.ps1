# Get-TaskFailures.ps1
# Scheduled tasks with LastTaskResult != 0.

function Get-TaskFailures {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        $rows = @()
        try {
            $rows = Get-ScheduledTask -ErrorAction Stop | ForEach-Object {
                $info = $_ | Get-ScheduledTaskInfo -ErrorAction SilentlyContinue
                [PSCustomObject]@{
                    TaskName    = $_.TaskName
                    Path        = $_.TaskPath
                    State       = $_.State.ToString()
                    LastResult  = $info.LastTaskResult
                    LastRunTime = $info.LastRunTime
                    NextRunTime = $info.NextRunTime
                }
            }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() }
        }
        return [PSCustomObject]@{ Error=$null; Rows=$rows }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'Scheduled tasks' 'ERROR' $data.Error 'Collection'; return $results }

    $fails = @($data.Rows | Where-Object { $_.LastResult -and $_.LastResult -ne 0 -and $_.LastResult -ne 267011 })  # 267011 = SCHED_S_TASK_HAS_NOT_RUN
    & $add "Failed tasks" $(if ($fails.Count -eq 0) { 'OK' } else { 'FAIL' }) "$($fails.Count) tasks with LastResult != 0" 'Summary'

    foreach ($r in $fails) {
        & $add "$($r.Path)$($r.TaskName)" 'FAIL' "LastResult=0x$('{0:X}' -f $r.LastResult) State=$($r.State) LastRun=$($r.LastRunTime)" 'Failures'
    }
    return $results
}
