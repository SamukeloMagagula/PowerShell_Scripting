# Get-NetworkConfig.ps1
# IP config, gateways, DNS servers, adapter state, routing table highlights.

function Get-NetworkConfig {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        $out = [ordered]@{}
        try {
            $out.Adapters = Get-NetAdapter -ErrorAction Stop |
                Select-Object Name, Status, LinkSpeed, MacAddress,
                              @{N='MediaType';E={$_.MediaType}},
                              @{N='Virtual';E={$_.Virtual}}
        } catch { $out.Adapters = @() }

        try {
            $out.IPConfig = Get-NetIPConfiguration -ErrorAction Stop | Where-Object { $_.NetAdapter.Status -eq 'Up' } |
                ForEach-Object {
                    [PSCustomObject]@{
                        Interface = $_.InterfaceAlias
                        IPv4      = ($_.IPv4Address.IPAddress   -join ', ')
                        IPv6      = ($_.IPv6Address.IPAddress   -join ', ')
                        Gateway   = ($_.IPv4DefaultGateway.NextHop -join ', ')
                        DNS       = ($_.DNSServer | Where-Object AddressFamily -eq 2 | Select-Object -ExpandProperty ServerAddresses) -join ', '
                    }
                }
        } catch { $out.IPConfig = @() }

        try {
            $out.DefaultRoutes = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
                Sort-Object RouteMetric |
                Select-Object InterfaceAlias, NextHop, RouteMetric, @{N='PrefixOrigin';E={$_.PrefixOrigin}}
        } catch { $out.DefaultRoutes = @() }

        # Duplicate IP / APIPA check
        $out.Apipa = @()
        foreach ($i in $out.IPConfig) {
            if ($i.IPv4 -match '^169\.254\.') { $out.Apipa += $i.Interface }
        }

        return [PSCustomObject]$out
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    # Adapters
    foreach ($a in $data.Adapters) {
        $st = switch ($a.Status) { 'Up' { 'OK' } 'Disabled' { 'INFO' } default { 'WARN' } }
        & $add "Adapter: $($a.Name)" $st "$($a.Status), $($a.LinkSpeed), MAC $($a.MacAddress)" 'Adapters'
    }

    # IP config per interface
    foreach ($i in $data.IPConfig) {
        $notes = "IPv4=$($i.IPv4) GW=$($i.Gateway) DNS=$($i.DNS)"
        & $add "IPConfig: $($i.Interface)" 'INFO' $notes 'IP Configuration'
    }

    # APIPA (169.254.x.x) — DHCP failure
    if ($data.Apipa.Count -gt 0) {
        & $add 'APIPA detected' 'FAIL' "Interfaces with 169.254/16 (DHCP likely failing): $($data.Apipa -join ', ')" 'IP Configuration'
    } else {
        & $add 'APIPA check' 'OK' 'No APIPA addresses present' 'IP Configuration'
    }

    # Default routes
    if ($data.DefaultRoutes.Count -eq 0) {
        & $add 'Default route' 'FAIL' 'No default gateway on any interface' 'Routing'
    } else {
        foreach ($r in $data.DefaultRoutes) {
            & $add "Default route via $($r.InterfaceAlias)" 'INFO' "NextHop=$($r.NextHop) Metric=$($r.RouteMetric)" 'Routing'
        }
    }

    return $results
}
