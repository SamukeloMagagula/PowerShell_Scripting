# Get-StaleDNSRecords.ps1
# Dynamic A records older than -Days in a zone. Useful before scavenging.

function Get-StaleDNSRecords {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Zone,
        [int]$Days = 30
    )

    $target = $TargetInfo.Target

    $block = {
        param($Zone, $Days)
        if (-not (Get-Command Get-DnsServerResourceRecord -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error = 'DnsServer module not available.'; Rows = @() }
        }
        try {
            $cutoff = (Get-Date).AddDays(-$Days)
            $rows = Get-DnsServerResourceRecord -ZoneName $Zone -RRType A -ErrorAction Stop |
                Where-Object { $_.TimeStamp -and $_.TimeStamp -lt $cutoff } |
                Select-Object HostName, @{N='IP';E={$_.RecordData.IPv4Address.IPAddressToString}}, TimeStamp, TimeToLive |
                Sort-Object TimeStamp
            return [PSCustomObject]@{ Error = $null; Rows = $rows }
        } catch {
            return [PSCustomObject]@{ Error = $_.Exception.Message; Rows = @() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Zone, $Days

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add "Stale records in $Zone" 'ERROR' $data.Error 'Collection'; return $results }

    $total = @($data.Rows).Count
    $st = if ($total -gt 50) { 'WARN' } elseif ($total -eq 0) { 'OK' } else { 'INFO' }
    & $add "Stale records in $Zone (> $Days days)" $st "$total records" 'Summary'

    foreach ($r in $data.Rows) {
        & $add $r.HostName 'INFO' "IP=$($r.IP) Timestamp=$($r.TimeStamp)" 'Records'
    }
    return $results
}
