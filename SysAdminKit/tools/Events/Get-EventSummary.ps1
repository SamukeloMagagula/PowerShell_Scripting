# Get-EventSummary.ps1
# Top N errors/warnings in System + Application logs over a lookback window.
# Groups by Source + EventID so recurring issues surface fast.

function Get-EventSummary {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$Hours = $Defaults.EventLookbackHours,
        [int]$TopN  = $Defaults.MaxEventsPerCategory,
        [string[]]$Logs = @('System','Application')
    )

    $target = $TargetInfo.Target

    $block = {
        param($Hours, $TopN, $Logs)
        $since = (Get-Date).AddHours(-$Hours)
        $out = [ordered]@{}
        foreach ($log in $Logs) {
            try {
                $events = Get-WinEvent -FilterHashtable @{ LogName = $log; Level = 1,2,3; StartTime = $since } -ErrorAction Stop
                $errors = $events | Where-Object { $_.Level -in 1,2 }
                $warns  = $events | Where-Object { $_.Level -eq 3 }
                $out[$log] = [PSCustomObject]@{
                    ErrorCount   = $errors.Count
                    WarningCount = $warns.Count
                    TopErrors    = $errors | Group-Object ProviderName, Id | Sort-Object Count -Descending | Select-Object -First $TopN `
                                       @{N='Source';E={$_.Group[0].ProviderName}},
                                       @{N='EventId';E={$_.Group[0].Id}},
                                       @{N='Count';E={$_.Count}},
                                       @{N='Latest';E={($_.Group | Sort-Object TimeCreated -Descending | Select-Object -First 1).TimeCreated}},
                                       @{N='Sample';E={($_.Group | Sort-Object TimeCreated -Descending | Select-Object -First 1).Message -replace '\s+',' ' -replace '(.{200}).+','$1...'}}
                    TopWarnings  = $warns  | Group-Object ProviderName, Id | Sort-Object Count -Descending | Select-Object -First $TopN `
                                       @{N='Source';E={$_.Group[0].ProviderName}},
                                       @{N='EventId';E={$_.Group[0].Id}},
                                       @{N='Count';E={$_.Count}},
                                       @{N='Latest';E={($_.Group | Sort-Object TimeCreated -Descending | Select-Object -First 1).TimeCreated}}
                }
            } catch {
                $out[$log] = [PSCustomObject]@{ Error = $_.Exception.Message }
            }
        }
        return [PSCustomObject]$out
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Hours, $TopN, $Logs

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    foreach ($log in $Logs) {
        $d = $data.$log
        if (-not $d) { continue }
        if ($d.Error) {
            & $add "$log log" 'ERROR' $d.Error 'Collection'
            continue
        }

        $es = if ($d.ErrorCount -gt 50) { 'FAIL' } elseif ($d.ErrorCount -gt 10) { 'WARN' } else { 'OK' }
        & $add "$log errors (${Hours}h)"   $es "$($d.ErrorCount) critical/error events"  "$log Summary"
        & $add "$log warnings (${Hours}h)" 'INFO' "$($d.WarningCount) warnings"           "$log Summary"

        foreach ($row in $d.TopErrors) {
            & $add "$($row.Source) / $($row.EventId)" 'FAIL' "$($row.Count)x, latest $($row.Latest). $($row.Sample)" "$log Errors"
        }
        foreach ($row in $d.TopWarnings) {
            & $add "$($row.Source) / $($row.EventId)" 'WARN' "$($row.Count)x, latest $($row.Latest)" "$log Warnings"
        }
    }

    return $results
}
