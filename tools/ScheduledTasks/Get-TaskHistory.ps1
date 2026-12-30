# Get-TaskHistory.ps1
# TaskScheduler/Operational events for a specific task.

function Get-TaskHistory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$TaskName,
        [int]$Hours = 48,
        [int]$Limit = 50
    )

    $target = $TargetInfo.Target

    $block = {
        param($TaskName, $Hours, $Limit)
        $since = (Get-Date).AddHours(-$Hours)
        try {
            $evts = Get-WinEvent -FilterHashtable @{
                LogName   = 'Microsoft-Windows-TaskScheduler/Operational'
                StartTime = $since
            } -ErrorAction Stop | Where-Object { $_.Message -like "*$TaskName*" }
            $rows = $evts | Select-Object TimeCreated, Id, LevelDisplayName,
                @{N='Msg';E={ ($_.Message -replace '\s+', ' ').Substring(0, [math]::Min(220, $_.Message.Length)) }} `
                -First $Limit
            return [PSCustomObject]@{ Error=$null; Rows=$rows }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $TaskName, $Hours, $Limit

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add "TaskScheduler events" 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($r in $data.Rows) {
        $st = if ($r.LevelDisplayName -eq 'Error') { 'FAIL' } elseif ($r.LevelDisplayName -eq 'Warning') { 'WARN' } else { 'INFO' }
        & $add "$($r.TimeCreated) Id=$($r.Id)" $st $r.Msg 'Events'
    }
    return $results
}
