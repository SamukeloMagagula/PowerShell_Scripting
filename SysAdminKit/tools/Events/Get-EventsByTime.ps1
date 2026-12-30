# Get-EventsByTime.ps1
# Events between two timestamps across multiple logs. Useful for incident timelines.

function Get-EventsByTime {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][datetime]$From,
        [datetime]$To = (Get-Date),
        [string[]]$Logs = @('System','Application'),
        [int[]]$Levels = @(1,2,3),
        [int]$Limit = 200
    )

    $target = $TargetInfo.Target

    $block = {
        param($From, $To, $Logs, $Levels, $Limit)
        $all = New-Object System.Collections.Generic.List[object]
        foreach ($log in $Logs) {
            try {
                $evts = Get-WinEvent -FilterHashtable @{ LogName=$log; Level=$Levels; StartTime=$From; EndTime=$To } -ErrorAction Stop
                foreach ($e in $evts) {
                    $all.Add([PSCustomObject]@{
                        Log = $log; Time = $e.TimeCreated; Level=$e.LevelDisplayName
                        Provider = $e.ProviderName; Id = $e.Id
                        Message = ($e.Message -replace '\s+', ' ').Substring(0, [math]::Min(220, $e.Message.Length))
                    })
                }
            } catch {}
        }
        return ,($all | Sort-Object Time | Select-Object -First $Limit)
    }

    $rows = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $From, $To, $Logs, $Levels, $Limit

    $results = New-Object System.Collections.Generic.List[object]
    foreach ($r in $rows) {
        $st = switch ($r.Level) { 'Critical' { 'FAIL' } 'Error' { 'FAIL' } 'Warning' { 'WARN' } default { 'INFO' } }
        $results.Add((New-SysAdminResult -Name "$($r.Time) $($r.Log)/$($r.Provider) Id=$($r.Id)" -Status $st -Notes $r.Message -Category $r.Log -Target $target))
    }
    return $results
}
