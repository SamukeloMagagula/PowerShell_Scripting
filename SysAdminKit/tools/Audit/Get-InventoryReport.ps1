# Get-InventoryReport.ps1
# Hardware + software inventory for CMDB-style capture.

function Get-InventoryReport {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        $out = [ordered]@{}
        $out.CS       = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
        $out.OS       = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
        $out.BIOS     = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue
        $out.CPU      = @(Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue)
        $out.Memory   = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue |
            Select-Object @{N='GB';E={[math]::Round($_.Capacity/1GB,0)}}, Speed, Manufacturer, PartNumber)
        $out.NICs     = @(Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=TRUE' -ErrorAction SilentlyContinue |
            Select-Object Description, MACAddress, @{N='IPv4';E={($_.IPAddress | Where-Object { $_ -notmatch ':' }) -join ','}})
        # Installed software (both 32 and 64-bit uninstall keys)
        $uninstall = @()
        foreach ($k in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                       'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*') {
            $uninstall += Get-ItemProperty $k -ErrorAction SilentlyContinue |
                Where-Object DisplayName | Select-Object DisplayName, DisplayVersion, Publisher
        }
        $out.Software = $uninstall | Sort-Object DisplayName -Unique
        return [PSCustomObject]$out
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.CS)   { & $add 'Make/Model' 'INFO' "$($data.CS.Manufacturer) $($data.CS.Model)" 'Hardware' }
    if ($data.BIOS) { & $add 'Serial'     'INFO' $data.BIOS.SerialNumber 'Hardware' }
    foreach ($c in $data.CPU)    { & $add 'CPU' 'INFO' "$($c.Name) ($($c.NumberOfCores)c / $($c.NumberOfLogicalProcessors)t)" 'Hardware' }
    foreach ($m in $data.Memory) { & $add 'DIMM' 'INFO' "$($m.GB)GB @ $($m.Speed)MHz $($m.Manufacturer) $($m.PartNumber)" 'Hardware' }
    foreach ($n in $data.NICs)   { & $add 'NIC' 'INFO' "$($n.Description) MAC=$($n.MACAddress) IPv4=$($n.IPv4)" 'Hardware' }
    if ($data.OS) { & $add 'OS' 'INFO' "$($data.OS.Caption) $($data.OS.Version)" 'Software' }
    & $add 'Installed software' 'INFO' "$(@($data.Software).Count) entries" 'Summary'
    foreach ($s in $data.Software) {
        & $add $s.DisplayName 'INFO' "Ver=$($s.DisplayVersion) Publisher=$($s.Publisher)" 'Software'
    }
    return $results
}
