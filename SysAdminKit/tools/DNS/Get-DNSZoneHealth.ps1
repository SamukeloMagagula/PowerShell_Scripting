# Get-DNSZoneHealth.ps1
# DNS server zones: type, replication scope, aging, dynamic update, record count.

function Get-DNSZoneHealth {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Command Get-DnsServerZone -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error = 'DnsServer module not available. Install RSAT: DNS Server Tools, and run on a DNS server.'; Rows = @() }
        }
        try {
            $rows = Get-DnsServerZone -ErrorAction Stop | ForEach-Object {
                $count = $null
                try { $count = @(Get-DnsServerResourceRecord -ZoneName $_.ZoneName -ErrorAction Stop).Count } catch {}
                [PSCustomObject]@{
                    ZoneName       = $_.ZoneName
                    ZoneType       = $_.ZoneType
                    IsAutoCreated  = $_.IsAutoCreated
                    DynamicUpdate  = $_.DynamicUpdate
                    IsAgingEnabled = $_.IsAgingEnabled
                    RecordCount    = $count
                }
            }
            return [PSCustomObject]@{ Error = $null; Rows = $rows }
        } catch {
            return [PSCustomObject]@{ Error = $_.Exception.Message; Rows = @() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'DNS zones' 'ERROR' $data.Error 'Collection'; return $results }

    & $add 'Zone count' 'INFO' "$(@($data.Rows).Count) zones" 'Summary'
    foreach ($z in $data.Rows) {
        $st = if ($z.DynamicUpdate -eq 'NonsecureAndSecure') { 'WARN' } else { 'OK' }
        & $add $z.ZoneName $st "Type=$($z.ZoneType) Dynamic=$($z.DynamicUpdate) Aging=$($z.IsAgingEnabled) Records=$($z.RecordCount)" 'Zones'
    }
    return $results
}
