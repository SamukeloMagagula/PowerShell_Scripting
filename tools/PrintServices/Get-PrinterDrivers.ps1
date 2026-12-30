# Get-PrinterDrivers.ps1
# Installed printer drivers, architecture, version.

function Get-PrinterDrivers {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target
    $block = {
        try { return Get-PrinterDriver -ErrorAction Stop | Select-Object Name, Manufacturer, DriverVersion, PrinterEnvironment }
        catch { return @{ Error=$_.Exception.Message } }
    }
    $rows = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }
    if ($rows -is [hashtable] -and $rows.Error) { & $add 'Printer drivers' 'ERROR' $rows.Error 'Collection'; return $results }
    foreach ($r in $rows) { & $add $r.Name 'INFO' "Vendor=$($r.Manufacturer) Ver=$($r.DriverVersion) Arch=$($r.PrinterEnvironment)" 'Drivers' }
    return $results
}
