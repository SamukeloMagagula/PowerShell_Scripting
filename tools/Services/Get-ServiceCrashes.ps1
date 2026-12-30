# Get-ServiceCrashes.ps1
# Service Control Manager events that indicate a service died or was restarted
# unexpectedly: 7024 (service terminated with error), 7031 (service terminated,
# recovery configured), 7034 (service terminated, no recovery), 7036 (state
# changed — noisy, so OFF by default).
#
# Use case: "Service X keeps stopping / restarting."

function Get-ServiceCrashes {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [string]$Name,
        [int]$Hours = 24,
        [switch]$IncludeStateChanges,
        [int]$Limit = 50
    )

    $target = $TargetInfo.Target

    $block = {
        param($Name, $Hours, $IncludeStateChanges, $Limit)

        $since = (Get-Date).AddHours(-$Hours)
        $ids = @(7024, 7031, 7034)
        if ($IncludeStateChanges) { $ids += 7036 }

        try {
            $evts = Get-WinEvent -FilterHashtable @{
                LogName      = 'System'
                ProviderName = 'Service Control Manager'
                Id           = $ids
                StartTime    = $since
            } -ErrorAction Stop
        } catch {
            return [PSCustomObject]@{ Error = $_.Exception.Message; Rows = @(); Total = 0 }
        }

        $rows = foreach ($e in $evts) {
            $svc    = $e.Properties[0].Value
            if ($Name -and ($svc -notlike "*$Name*")) { continue }
            $reason = if ($e.Properties.Count -ge 2) { $e.Properties[1].Value } else { $null }
            [PSCustomObject]@{
                Time     = $e.TimeCreated
                EventId  = $e.Id
                Service  = $svc
                Reason   = $reason
                Message  = ($e.Message -replace '\s+', ' ')
            }
        }
        $rows = @($rows)
        return [PSCustomObject]@{
            Error = $null
            Total = $rows.Count
            Rows  = $rows | Sort-Object Time -Descending | Select-Object -First $Limit
            ByService = $rows | Group-Object Service | Sort-Object Count -Descending | Select-Object Name, Count -First $Limit
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Name, $Hours, $IncludeStateChanges.IsPresent, $Limit

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) {
        & $add 'SCM events' 'ERROR' $data.Error 'Collection'
        return $results
    }

    $hdr = if ($Name) { "Crash events for '$Name' (last ${Hours}h)" } else { "Crash events (last ${Hours}h)" }
    $hs  = if ($data.Total -eq 0) { 'OK' } elseif ($data.Total -gt 10) { 'FAIL' } else { 'WARN' }
    & $add $hdr $hs "$($data.Total) events" 'Summary'

    foreach ($g in $data.ByService) {
        $gs = if ($g.Count -gt 5) { 'FAIL' } elseif ($g.Count -gt 1) { 'WARN' } else { 'INFO' }
        & $add $g.Name $gs "$($g.Count) crash events" 'By Service'
    }

    foreach ($r in $data.Rows) {
        $es = switch ($r.EventId) {
            7024 { 'FAIL' }
            7031 { 'FAIL' }
            7034 { 'FAIL' }
            7036 { 'INFO' }
            default { 'WARN' }
        }
        $notes = "ID $($r.EventId) at $($r.Time): $($r.Message.Substring(0,[math]::Min(220, $r.Message.Length)))"
        & $add $r.Service $es $notes 'Events'
    }

    return $results
}
