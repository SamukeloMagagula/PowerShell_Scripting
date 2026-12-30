# Get-VMInventory.ps1
# VMs on this host: state, uptime, memory pressure, CPU count.

function Get-VMInventory {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Command Get-VM -ErrorAction SilentlyContinue)) { return [PSCustomObject]@{ Error='Hyper-V module not installed.'; Rows=@() } }
        try {
            $rows = Get-VM -ErrorAction Stop | Select-Object Name, State, CPUUsage, Status,
                @{N='MemAssignedGB';E={[math]::Round($_.MemoryAssigned/1GB,2)}},
                @{N='UptimeHours';E={[math]::Round($_.Uptime.TotalHours,1)}},
                ProcessorCount, MemoryDemand, IntegrationServicesState
            return [PSCustomObject]@{ Error=$null; Rows=$rows }
        } catch { return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() } }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }
    if ($data.Error) { & $add 'Hyper-V' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($v in $data.Rows) {
        $st = switch ($v.State) { 'Running' { 'OK' } 'Off' { 'INFO' } 'Paused' { 'WARN' } default { 'WARN' } }
        & $add $v.Name $st "$($v.State) CPU=$($v.CPUUsage)% Mem=$($v.MemAssignedGB)GB Uptime=$($v.UptimeHours)h IC=$($v.IntegrationServicesState)" 'VMs'
    }
    return $results
}
