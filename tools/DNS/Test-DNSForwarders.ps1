# Test-DNSForwarders.ps1
# Query each configured forwarder for a known external domain and check it responds.

function Test-DNSForwarders {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [string]$TestDomain = 'microsoft.com'
    )

    $target = $TargetInfo.Target

    $block = {
        param($TestDomain)
        if (-not (Get-Command Get-DnsServerForwarder -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error = 'DnsServer module not available.'; Rows = @() }
        }
        try {
            $fwds = Get-DnsServerForwarder -ErrorAction Stop
            $ips = @($fwds.IPAddress | ForEach-Object { $_.IPAddressToString })
            $rows = foreach ($ip in $ips) {
                $ok = $false; $err = $null
                try { $null = Resolve-DnsName -Name $TestDomain -Server $ip -ErrorAction Stop; $ok = $true } catch { $err = $_.Exception.Message }
                [PSCustomObject]@{ Forwarder = $ip; OK = $ok; Error = $err }
            }
            return [PSCustomObject]@{ Error = $null; Rows = $rows }
        } catch {
            return [PSCustomObject]@{ Error = $_.Exception.Message; Rows = @() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $TestDomain

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'Forwarders' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($r in $data.Rows) {
        if ($r.OK) { & $add $r.Forwarder 'OK' "Resolved $TestDomain" 'Forwarders' }
        else       { & $add $r.Forwarder 'FAIL' $r.Error 'Forwarders' }
    }
    return $results
}
