# Get-LogonFailures.ps1
# Parses Security log for failed logons (4625) and lockouts (4740).
# Groups by account and source workstation/IP so you can spot the attacker/misconfigured app.

function Get-LogonFailures {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$Hours   = 24,
        [string]$User,
        [int]$TopN    = 20
    )

    $target = $TargetInfo.Target

    $block = {
        param($Hours, $User, $TopN)

        $since = (Get-Date).AddHours(-$Hours)
        $result = [ordered]@{ Failed = @(); Lockouts = @(); Counts = $null; Error = $null }

        try {
            # 4625 — failed logon
            $failed = Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 4625; StartTime = $since } -ErrorAction Stop
            if ($User) { $failed = $failed | Where-Object { $_.Properties[5].Value -eq $User } }

            $result.Failed = $failed | ForEach-Object {
                [PSCustomObject]@{
                    Time        = $_.TimeCreated
                    Account     = $_.Properties[5].Value
                    Domain      = $_.Properties[6].Value
                    SourceHost  = $_.Properties[11].Value
                    SourceIP    = $_.Properties[19].Value
                    LogonType   = $_.Properties[10].Value
                    FailReason  = $_.Properties[8].Value   # status
                    SubStatus   = $_.Properties[9].Value
                }
            }

            # 4740 — account locked
            $lockouts = Get-WinEvent -FilterHashtable @{ LogName = 'Security'; Id = 4740; StartTime = $since } -ErrorAction SilentlyContinue
            if ($User) { $lockouts = $lockouts | Where-Object { $_.Properties[0].Value -eq $User } }
            $result.Lockouts = $lockouts | ForEach-Object {
                [PSCustomObject]@{
                    Time       = $_.TimeCreated
                    Account    = $_.Properties[0].Value
                    SourceHost = $_.Properties[1].Value
                }
            }

            # Aggregate
            $result.Counts = [PSCustomObject]@{
                FailedTotal     = $result.Failed.Count
                LockoutsTotal   = $result.Lockouts.Count
                TopAccounts     = $result.Failed | Group-Object Account    | Sort-Object Count -Descending | Select-Object -First $TopN Name, Count
                TopSourceHosts  = $result.Failed | Group-Object SourceHost | Sort-Object Count -Descending | Select-Object -First $TopN Name, Count
                TopSourceIPs    = $result.Failed | Group-Object SourceIP   | Sort-Object Count -Descending | Select-Object -First $TopN Name, Count
            }
        } catch {
            $result.Error = $_.Exception.Message
        }

        return [PSCustomObject]$result
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Hours, $User, $TopN

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) {
        & $add 'Security log' 'ERROR' $data.Error 'Collection'
        return $results
    }

    # Headlines
    $failS = if ($data.Counts.FailedTotal -eq 0) { 'OK' } elseif ($data.Counts.FailedTotal -gt 50) { 'FAIL' } else { 'WARN' }
    & $add "Failed logons (last ${Hours}h)" $failS "$($data.Counts.FailedTotal) events" 'Summary'

    $lockS = if ($data.Counts.LockoutsTotal -eq 0) { 'OK' } else { 'WARN' }
    & $add "Lockouts (last ${Hours}h)" $lockS "$($data.Counts.LockoutsTotal) events" 'Summary'

    # Top offenders
    foreach ($row in $data.Counts.TopAccounts)    { & $add "Account: $($row.Name)"      'INFO' "$($row.Count) failed logons" 'Top Accounts' }
    foreach ($row in $data.Counts.TopSourceHosts) { & $add "Source host: $($row.Name)"  'INFO' "$($row.Count) failures"       'Top Sources' }
    foreach ($row in $data.Counts.TopSourceIPs)   { & $add "Source IP: $($row.Name)"    'INFO' "$($row.Count) failures"       'Top Sources' }

    # Lockout details
    foreach ($l in $data.Lockouts) {
        & $add "Lockout: $($l.Account)" 'WARN' "$($l.Time) from $($l.SourceHost)" 'Lockouts'
    }

    # Recent raw failures (first 10)
    foreach ($f in ($data.Failed | Select-Object -First 10)) {
        & $add "$($f.Time)" 'INFO' "Acct=$($f.Account) From=$($f.SourceHost)/$($f.SourceIP) Type=$($f.LogonType) Status=$($f.SubStatus)" 'Recent Failures'
    }

    return $results
}
