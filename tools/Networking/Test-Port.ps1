# Test-Port.ps1
# Fleet-safe TCP port reachability test. Runs FROM the TargetInfo vantage point
# TO one or more Destinations on one or more Ports.

function Test-Port {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string[]]$Destination,
        [Parameter(Mandatory)][int[]]$Port,
        [int]$TimeoutMs = 2000
    )

    $target = $TargetInfo.Target

    $block = {
        param($Destinations, $Ports, $TimeoutMs)
        $out = New-Object System.Collections.Generic.List[object]
        foreach ($d in $Destinations) {
            foreach ($p in $Ports) {
                $client = New-Object System.Net.Sockets.TcpClient
                $ok = $false
                $err = $null
                $start = Get-Date
                try {
                    $iar = $client.BeginConnect($d, $p, $null, $null)
                    if ($iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) {
                        $client.EndConnect($iar)
                        $ok = $client.Connected
                    } else {
                        $err = "timeout after ${TimeoutMs}ms"
                    }
                } catch {
                    $err = $_.Exception.Message
                } finally {
                    try { $client.Close() } catch {}
                }
                $elapsed = [int]((Get-Date) - $start).TotalMilliseconds
                $out.Add([PSCustomObject]@{
                    Destination = $d
                    Port        = $p
                    Open        = $ok
                    LatencyMs   = $elapsed
                    Error       = $err
                })
            }
        }
        return $out
    }

    $rows = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Destination, $Port, $TimeoutMs

    $results = New-Object System.Collections.Generic.List[object]
    foreach ($r in $rows) {
        $status = if ($r.Open) { 'OK' } else { 'FAIL' }
        $notes  = if ($r.Open) { "open ($($r.LatencyMs) ms)" } else { "closed/filtered - $($r.Error)" }
        $name   = '{0}:{1}' -f $r.Destination, $r.Port
        $cat    = "From $target"
        $results.Add((New-SysAdminResult -Name $name -Status $status -Notes $notes -Category $cat -Target $target))
    }
    return $results
}
