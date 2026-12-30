# Get-DiskHealth.ps1
# Physical disks + health + SMART-reliability counters.

function Get-DiskHealth {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        $out = [ordered]@{}
        try {
            $out.Disks = Get-PhysicalDisk -ErrorAction Stop | ForEach-Object {
                $rc = $null
                try { $rc = Get-StorageReliabilityCounter -PhysicalDisk $_ -ErrorAction Stop } catch {}
                [PSCustomObject]@{
                    FriendlyName   = $_.FriendlyName
                    SerialNumber   = $_.SerialNumber
                    MediaType      = $_.MediaType
                    BusType        = $_.BusType
                    HealthStatus   = $_.HealthStatus.ToString()
                    OperationalStatus = ($_.OperationalStatus -join ',')
                    SizeGB         = [math]::Round($_.Size / 1GB, 1)
                    ReadErrors     = $rc.ReadErrorsTotal
                    WriteErrors    = $rc.WriteErrorsTotal
                    Temperature    = $rc.Temperature
                    PowerOnHours   = $rc.PowerOnHours
                    Wear           = $rc.Wear
                }
            }
        } catch { $out.Error = $_.Exception.Message; $out.Disks = @() }
        return [PSCustomObject]$out
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'Disks' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($d in $data.Disks) {
        $st = switch ($d.HealthStatus) { 'Healthy' { 'OK' } 'Warning' { 'WARN' } 'Unhealthy' { 'FAIL' } default { 'WARN' } }
        $notes = "$($d.MediaType)/$($d.BusType) $($d.SizeGB)GB SN=$($d.SerialNumber) Op=$($d.OperationalStatus)"
        if ($d.ReadErrors)  { $notes += " ReadErr=$($d.ReadErrors)" }
        if ($d.WriteErrors) { $notes += " WriteErr=$($d.WriteErrors)" }
        if ($d.Temperature) { $notes += " TempC=$($d.Temperature)" }
        if ($d.Wear)        { $notes += " Wear=$($d.Wear)%" }
        & $add $d.FriendlyName $st $notes 'Disks'
    }
    return $results
}
