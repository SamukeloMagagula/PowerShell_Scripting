# Get-ClusterEvents.ps1
# Tail cluster log + Microsoft-Windows-FailoverClustering/Operational events.

function Get-ClusterEvents {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$Hours = 24,
        [int]$Limit = 50
    )

    $target = $TargetInfo.Target

    $block = {
        param($Hours, $Limit)
        $since = (Get-Date).AddHours(-$Hours)
        try {
            $evts = Get-WinEvent -FilterHashtable @{
                LogName='Microsoft-Windows-FailoverClustering/Operational'
                Level=1,2,3; StartTime=$since
            } -ErrorAction Stop |
                Select-Object TimeCreated, Id, LevelDisplayName, @{N='Msg';E={ ($_.Message -replace '\s+', ' ').Substring(0, [math]::Min(220, $_.Message.Length))}} -First $Limit
            return [PSCustomObject]@{ Error=$null; Rows=$evts }
        } catch { return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() } }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Hours, $Limit

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }
    if ($data.Error) { & $add 'Cluster events' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($r in $data.Rows) {
        $st = if ($r.LevelDisplayName -in 'Critical','Error') { 'FAIL' } elseif ($r.LevelDisplayName -eq 'Warning') { 'WARN' } else { 'INFO' }
        & $add "$($r.TimeCreated) Id=$($r.Id)" $st $r.Msg 'Events'
    }
    return $results
}
