# Repair-AppPool.ps1
# Safe app pool actions: Start / Stop / Recycle. DRY-RUN unless -Apply.

function Repair-AppPool {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Name,
        [ValidateSet('Recycle','Start','Stop')][string]$Operation = 'Recycle',
        [switch]$Apply
    )

    $target = $TargetInfo.Target

    $block = {
        param($Name, $Operation, $Apply)
        if (-not (Get-Module -ListAvailable WebAdministration)) {
            return [PSCustomObject]@{ Error='WebAdministration not available.'; }
        }
        Import-Module WebAdministration -ErrorAction SilentlyContinue
        try {
            $before = (Get-Item "IIS:\AppPools\$Name" -ErrorAction Stop).State
        } catch {
            return [PSCustomObject]@{ Error="AppPool '$Name' not found: $($_.Exception.Message)" }
        }

        if (-not $Apply) {
            return [PSCustomObject]@{ Error=$null; Applied=$false; Before=$before; After=$before; Action="WOULD $Operation $Name" }
        }
        try {
            switch ($Operation) {
                'Recycle' { Restart-WebAppPool -Name $Name -ErrorAction Stop }
                'Start'   { Start-WebAppPool   -Name $Name -ErrorAction Stop }
                'Stop'    { Stop-WebAppPool    -Name $Name -ErrorAction Stop }
            }
            $after = (Get-Item "IIS:\AppPools\$Name").State
            return [PSCustomObject]@{ Error=$null; Applied=$true; Before=$before; After=$after; Action="$Operation $Name" }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Applied=$true; Before=$before; After=$null }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Name, $Operation, $Apply.IsPresent

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add "AppPool $Name" 'ERROR' $data.Error 'Collection'; return $results }
    & $add 'Mode' $(if ($data.Applied) { 'INFO' } else { 'WARN' }) $(if ($data.Applied) { 'APPLIED' } else { 'DRY-RUN — pass -Apply to actually change state.' }) 'Plan'
    & $add 'Before' 'INFO' $data.Before 'State'
    & $add 'Action' 'INFO' $data.Action 'Actions'
    if ($data.Applied) { & $add 'After' 'OK' $data.After 'State' }
    return $results
}
