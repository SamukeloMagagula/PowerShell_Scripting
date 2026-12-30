# Get-TraceRoute.ps1
# Traceroute with per-hop DNS reverse lookup, run FROM the TargetInfo vantage point.

function Get-TraceRoute {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Destination,
        [int]$MaxHops = 20,
        [int]$TimeoutMs = 2000
    )

    $target = $TargetInfo.Target

    $block = {
        param($Destination, $MaxHops, $TimeoutMs)

        $hops = New-Object System.Collections.Generic.List[object]
        $ping = New-Object System.Net.NetworkInformation.Ping
        $opts = New-Object System.Net.NetworkInformation.PingOptions(1, $true)
        $buf  = [byte[]](1..32)

        for ($ttl = 1; $ttl -le $MaxHops; $ttl++) {
            $opts.Ttl = $ttl
            $start = Get-Date
            try {
                $reply = $ping.Send($Destination, $TimeoutMs, $buf, $opts)
            } catch {
                $hops.Add([PSCustomObject]@{ Hop = $ttl; Address = $null; HostName = $null; LatencyMs = $null; Status = $_.Exception.Message })
                continue
            }
            $elapsed = [int]((Get-Date) - $start).TotalMilliseconds
            $addr = if ($reply.Address) { $reply.Address.ToString() } else { $null }
            $hostName = $null
            if ($addr) {
                try { $hostName = ([System.Net.Dns]::GetHostEntry($addr)).HostName } catch {}
            }
            $hops.Add([PSCustomObject]@{
                Hop       = $ttl
                Address   = $addr
                HostName  = $hostName
                LatencyMs = $elapsed
                Status    = $reply.Status.ToString()
            })
            if ($reply.Status -eq 'Success') { break }
        }

        return $hops
    }

    $hops = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Destination, $MaxHops, $TimeoutMs

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    $reached = $false
    foreach ($h in $hops) {
        $st = switch ($h.Status) {
            'Success'       { $reached = $true; 'OK' }
            'TtlExpired'    { 'INFO' }
            'TimedOut'      { 'WARN' }
            default         { 'WARN' }
        }
        if ($h.Address) {
            $hostPart = ''
            if ($h.HostName -and $h.HostName -ne $h.Address) { $hostPart = " ($($h.HostName))" }
            $notes = '{0}{1} - {2} ms, {3}' -f $h.Address, $hostPart, $h.LatencyMs, $h.Status
        } else {
            $notes = "* - $($h.Status)"
        }
        $hopName = 'Hop {0,2}' -f $h.Hop
        $cat     = "Trace to $Destination"
        & $add $hopName $st $notes $cat
    }

    $finalStatus = if ($reached) { 'OK' } else { 'FAIL' }
    $finalNotes  = if ($reached) { "$Destination reached in $($hops.Count) hops" } else { "$Destination NOT reached in $MaxHops hops" }
    & $add 'Destination reached' $finalStatus $finalNotes 'Summary'

    return $results
}
