# Get-RDLicenseState.ps1
# RD Licensing: configured license servers, CAL counts.

function Get-RDLicenseState {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        $out = [ordered]@{}
        try {
            $svc = Get-Service -Name TermServLicensing -ErrorAction SilentlyContinue
            $out.Service = if ($svc) { $svc.Status.ToString() } else { $null }
            # License servers configured for this host (via WMI)
            $cfg = Get-CimInstance -ClassName Win32_TSLicenseServer -Namespace root\cimv2\TerminalServices -ErrorAction SilentlyContinue
            $out.LicenseServers = $cfg | Select-Object -ExpandProperty Name
            # KeyPacks
            $packs = Get-CimInstance -ClassName Win32_TSLicenseKeyPack -Namespace root\cimv2 -ErrorAction SilentlyContinue |
                Select-Object ProductVersion, TypeAndModel, TotalLicenses, IssuedLicenses, AvailableLicenses
            $out.KeyPacks = $packs
            return [PSCustomObject]$out
        } catch { $out.Error = $_.Exception.Message; return [PSCustomObject]$out }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'RD Licensing' 'ERROR' $data.Error 'Collection'; return $results }
    if ($data.Service) { & $add 'TermServLicensing' 'INFO' $data.Service 'Service' }
    foreach ($ls in $data.LicenseServers) { & $add 'License server' 'INFO' $ls 'Config' }
    foreach ($k in $data.KeyPacks) {
        $st = if ($k.AvailableLicenses -lt 5) { 'WARN' } else { 'OK' }
        & $add "$($k.ProductVersion) $($k.TypeAndModel)" $st "Total=$($k.TotalLicenses) Issued=$($k.IssuedLicenses) Avail=$($k.AvailableLicenses)" 'CALs'
    }
    return $results
}
