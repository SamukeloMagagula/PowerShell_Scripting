# Test-DNSResolution.ps1
# Forward + reverse DNS lookup for a name, optionally queried against multiple servers.
# Uses a static scriptblock with typed parameters - no dynamic code generation.

function Test-DNSResolution {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Name,
        [string[]]$Server
    )

    $target = $TargetInfo.Target

    $block = {
        param([string]$Name, [string[]]$Server)

        $out = New-Object System.Collections.Generic.List[object]
        $servers = @($Server | Where-Object { $_ })
        if ($servers.Count -eq 0) { $servers = @('__default__') }

        $ipAddresses = New-Object System.Collections.Generic.List[string]
        foreach ($s in $servers) {
            try {
                $rp = @{ Name = $Name; ErrorAction = 'Stop' }
                if ($s -ne '__default__') { $rp.Server = $s }
                $fwd = Resolve-DnsName @rp | Where-Object { $_.Type -in 'A','AAAA','CNAME' }
                $parts = New-Object System.Collections.Generic.List[string]
                foreach ($x in $fwd) {
                    $val = if ($x.IPAddress) { $x.IPAddress } else { $x.NameHost }
                    [void]$parts.Add("$($x.Type)=$val")
                    if ($x.Type -eq 'A' -and $x.IPAddress) { [void]$ipAddresses.Add($x.IPAddress) }
                }
                [void]$out.Add([PSCustomObject]@{ Server=$s; Direction='Forward'; Query=$Name; Result=($parts -join '; '); Error=$null })
            } catch {
                [void]$out.Add([PSCustomObject]@{ Server=$s; Direction='Forward'; Query=$Name; Result=$null; Error=$_.Exception.Message })
            }
        }

        $uniqueIPs = $ipAddresses | Sort-Object -Unique
        foreach ($ip in $uniqueIPs) {
            foreach ($s in $servers) {
                try {
                    $rp = @{ Name = $ip; ErrorAction = 'Stop' }
                    if ($s -ne '__default__') { $rp.Server = $s }
                    $rev = Resolve-DnsName @rp
                    $names = @($rev | Where-Object Type -eq 'PTR' | ForEach-Object { $_.NameHost }) -join '; '
                    [void]$out.Add([PSCustomObject]@{ Server=$s; Direction='Reverse'; Query=$ip; Result=$names; Error=$null })
                } catch {
                    [void]$out.Add([PSCustomObject]@{ Server=$s; Direction='Reverse'; Query=$ip; Result=$null; Error=$_.Exception.Message })
                }
            }
        }

        $out.ToArray()
    }

    # Pass $Server as @() instead of $null to satisfy [string[]] binding
    $serverArg = if ($Server) { ,$Server } else { ,@() }
    $rows = @(Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Name, $serverArg)

    $results = New-Object System.Collections.Generic.List[object]
    foreach ($r in $rows) {
        $serverTag = if ($r.Server -eq '__default__') { 'default DNS' } else { $r.Server }
        $st = if ($r.Error) { 'FAIL' } else { 'OK' }
        $notes = if ($r.Error) { $r.Error } else { $r.Result }
        $results.Add((New-SysAdminResult -Name "$($r.Direction) via $serverTag" -Status $st -Notes "$($r.Query) -> $notes" -Category $r.Direction -Target $target))
    }
    return $results.ToArray()
}
