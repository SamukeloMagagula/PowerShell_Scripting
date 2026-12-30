# Get-DHCPLeases.ps1
# Active leases. Filter by hostname / MAC / scope.

function Get-DHCPLeases {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [string]$HostLike,
        [string]$MacLike,
        [string]$ScopeId,
        [int]$Limit = 100
    )

    $target = $TargetInfo.Target

    $block = {
        param($HostLike, $MacLike, $ScopeId, $Limit)
        if (-not (Get-Command Get-DhcpServerv4Lease -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error='DHCP module not present.'; Rows=@() }
        }
        try {
            $scopes = if ($ScopeId) { ,$ScopeId } else { (Get-DhcpServerv4Scope -ErrorAction Stop).ScopeId }
            $all = foreach ($s in $scopes) { Get-DhcpServerv4Lease -ScopeId $s -ErrorAction SilentlyContinue }
            if ($HostLike) { $all = $all | Where-Object { $_.HostName -like "*$HostLike*" } }
            if ($MacLike)  { $all = $all | Where-Object { $_.ClientId -like "*$MacLike*" } }
            $rows = $all | Select-Object ScopeId, IPAddress, HostName, ClientId, AddressState, LeaseExpiryTime -First $Limit
            return [PSCustomObject]@{ Error=$null; Rows=$rows; Total=@($all).Count }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@(); Total=0 }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $HostLike, $MacLike, $ScopeId, $Limit

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'DHCP leases' 'ERROR' $data.Error 'Collection'; return $results }

    & $add 'Leases' 'INFO' "$($data.Total) leases matched (showing first $Limit)" 'Summary'
    foreach ($r in $data.Rows) {
        & $add "$($r.IPAddress)" 'INFO' "Host=$($r.HostName) MAC=$($r.ClientId) State=$($r.AddressState) Expiry=$($r.LeaseExpiryTime)" 'Leases'
    }
    return $results
}
