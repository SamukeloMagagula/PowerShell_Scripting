# Get-ServiceDeps.ps1
# Service dependency + dependents tree with current state.
# Use case: "Service X won't start, what does it need / what needs it?"

function Get-ServiceDeps {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Name
    )

    $target = $TargetInfo.Target

    $block = {
        param($Name)
        try {
            $svc = Get-Service -Name $Name -ErrorAction Stop
        } catch {
            return [PSCustomObject]@{ Found = $false; Error = $_.Exception.Message }
        }
        $deps = $svc.ServicesDependedOn | Select-Object Name, DisplayName, @{N='Status';E={$_.Status.ToString()}}, @{N='StartType';E={(Get-Service $_.Name).StartType.ToString()}}
        $dependents = $svc.DependentServices | Select-Object Name, DisplayName, @{N='Status';E={$_.Status.ToString()}}, @{N='StartType';E={(Get-Service $_.Name).StartType.ToString()}}
        # Query the WMI/CIM-side account identity (not on Get-Service)
        $extra = $null
        try {
            $extra = Get-CimInstance Win32_Service -Filter "Name='$($svc.Name)'" -ErrorAction Stop |
                Select-Object StartName, PathName, DelayedAutoStart, ProcessId, State
        } catch {}
        return [PSCustomObject]@{
            Found       = $true
            Name        = $svc.Name
            DisplayName = $svc.DisplayName
            Status      = $svc.Status.ToString()
            StartType   = $svc.StartType.ToString()
            StartName   = $extra.StartName
            PathName    = $extra.PathName
            ProcessId   = $extra.ProcessId
            DelayedAutoStart = $extra.DelayedAutoStart
            Dependencies= $deps
            Dependents  = $dependents
            Error       = $null
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Name

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if (-not $data.Found) {
        & $add "Service '$Name'" 'FAIL' $data.Error 'Lookup'
        return $results
    }

    # Service itself
    $st = switch ($data.Status) {
        'Running' { 'OK' }
        'Stopped' { if ($data.StartType -eq 'Disabled') { 'INFO' } else { 'FAIL' } }
        default   { 'WARN' }
    }
    & $add "$($data.DisplayName)" $st "Name=$($data.Name) Status=$($data.Status) StartType=$($data.StartType) PID=$($data.ProcessId)" 'Service'
    if ($data.StartName) { & $add 'Runs as'  'INFO' $data.StartName 'Service' }
    if ($data.PathName)  { & $add 'Path'     'INFO' $data.PathName  'Service' }
    if ($data.DelayedAutoStart) { & $add 'Start' 'INFO' 'Automatic (Delayed Start)' 'Service' }

    # Dependencies (things this service needs)
    if (@($data.Dependencies).Count -eq 0) {
        & $add 'Dependencies' 'OK' 'None' 'Needs'
    } else {
        foreach ($d in $data.Dependencies) {
            $ds = switch ($d.Status) {
                'Running' { 'OK' }
                'Stopped' { if ($d.StartType -eq 'Disabled') { 'FAIL' } else { 'WARN' } }
                default   { 'WARN' }
            }
            & $add $d.Name $ds "$($d.DisplayName) — $($d.Status) ($($d.StartType))" 'Needs'
        }
    }

    # Dependents (things that need this service)
    if (@($data.Dependents).Count -eq 0) {
        & $add 'Dependents' 'OK' 'Nothing depends on this service' 'Needed by'
    } else {
        foreach ($d in $data.Dependents) {
            $ds = switch ($d.Status) {
                'Running' { 'OK' }
                'Stopped' { 'INFO' }
                default   { 'WARN' }
            }
            & $add $d.Name $ds "$($d.DisplayName) — $($d.Status) ($($d.StartType))" 'Needed by'
        }
    }

    return $results
}
