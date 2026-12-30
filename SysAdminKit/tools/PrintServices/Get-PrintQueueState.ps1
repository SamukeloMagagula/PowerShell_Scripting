# Get-PrintQueueState.ps1
# Print queues + current job count + printer error state.

function Get-PrintQueueState {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        $out = [ordered]@{}
        $out.Spooler = Get-Service Spooler -ErrorAction SilentlyContinue
        try {
            $out.Printers = Get-Printer -ErrorAction Stop | ForEach-Object {
                $count = (Get-PrintJob -PrinterName $_.Name -ErrorAction SilentlyContinue | Measure-Object).Count
                [PSCustomObject]@{
                    Name         = $_.Name
                    PrinterStatus= $_.PrinterStatus
                    JobCount     = $count
                    Published    = $_.Published
                    Shared       = $_.Shared
                    DriverName   = $_.DriverName
                    PortName     = $_.PortName
                }
            }
        } catch { $out.Error = $_.Exception.Message; $out.Printers = @() }
        return [PSCustomObject]$out
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Spooler) {
        $st = if ($data.Spooler.Status -eq 'Running') { 'OK' } else { 'FAIL' }
        & $add 'Spooler service' $st $data.Spooler.Status 'Service'
    }
    if ($data.Error) { & $add 'Printers' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($p in $data.Printers) {
        $st = switch ($p.PrinterStatus) { 'Normal' { 'OK' } 'Idle' { 'OK' } 'Processing' { 'OK' } 'Paused' { 'WARN' } 'Offline' { 'WARN' } 'Error' { 'FAIL' } default { 'WARN' } }
        if ($p.JobCount -gt 20) { $st = 'WARN' }
        & $add $p.Name $st "Status=$($p.PrinterStatus) Jobs=$($p.JobCount) Port=$($p.PortName) Driver=$($p.DriverName)" 'Printers'
    }
    return $results
}
