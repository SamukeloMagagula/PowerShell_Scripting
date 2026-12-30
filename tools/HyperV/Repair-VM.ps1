# Repair-VM.ps1
# Safe VM lifecycle: Start / Shutdown / TurnOff / Save. DRY-RUN unless -Apply.

function Repair-VM {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Name,
        [ValidateSet('Start','Shutdown','TurnOff','Save')][string]$Operation = 'Start',
        [switch]$Apply
    )

    $target = $TargetInfo.Target

    $block = {
        param($Name, $Operation, $Apply)
        if (-not (Get-Command Get-VM -ErrorAction SilentlyContinue)) { return [PSCustomObject]@{ Error='Hyper-V module not installed.' } }
        try {
            $vm = Get-VM -Name $Name -ErrorAction Stop
        } catch { return [PSCustomObject]@{ Error=$_.Exception.Message } }
        $before = $vm.State.ToString()
        if (-not $Apply) { return [PSCustomObject]@{ Error=$null; Applied=$false; Before=$before; After=$before; Action="WOULD $Operation $Name" } }
        try {
            switch ($Operation) {
                'Start'    { Start-VM $Name -ErrorAction Stop }
                'Shutdown' { Stop-VM  $Name -Force -ErrorAction Stop }
                'TurnOff'  { Stop-VM  $Name -TurnOff -Force -ErrorAction Stop }
                'Save'     { Save-VM  $Name -ErrorAction Stop }
            }
            $after = (Get-VM $Name).State.ToString()
            return [PSCustomObject]@{ Error=$null; Applied=$true; Before=$before; After=$after; Action="$Operation $Name" }
        } catch { return [PSCustomObject]@{ Error=$_.Exception.Message; Applied=$true; Before=$before; After=$null } }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Name, $Operation, $Apply.IsPresent

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }
    if ($data.Error) { & $add "VM $Name" 'ERROR' $data.Error 'Collection'; return $results }
    & $add 'Mode' $(if ($data.Applied) { 'INFO' } else { 'WARN' }) $(if ($data.Applied) { 'APPLIED' } else { 'DRY-RUN - pass -Apply' }) 'Plan'
    & $add 'Before' 'INFO' $data.Before 'State'
    & $add 'Action' 'INFO' $data.Action 'Actions'
    if ($data.Applied) { & $add 'After' 'OK' $data.After 'State' }
    return $results
}
