# Repair-Service.ps1
# Safe service remediation: stop/start, optionally fix start type.
# MUTATING — does nothing without -Apply. Default is dry-run showing exactly
# what WOULD change.
#
# Use case: "Print Spooler is down, restart it", "Service set to Disabled, re-enable it".

function Repair-Service {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Name,
        [ValidateSet('Restart','Start','Stop')][string]$Operation = 'Restart',
        [ValidateSet('Automatic','AutomaticDelayed','Manual','Disabled')][string]$StartType,
        [switch]$Apply
    )

    $target = $TargetInfo.Target

    $block = {
        param($Name, $Operation, $StartType, $Apply)

        try {
            $svc = Get-Service -Name $Name -ErrorAction Stop
        } catch {
            return [PSCustomObject]@{ Found = $false; Error = $_.Exception.Message }
        }

        $before = [PSCustomObject]@{
            Status    = $svc.Status.ToString()
            StartType = $svc.StartType.ToString()
        }
        $actions = New-Object System.Collections.Generic.List[string]
        $errors  = New-Object System.Collections.Generic.List[string]

        if (-not $Apply) {
            # Dry-run plan only
            switch ($Operation) {
                'Restart' { $actions.Add("WOULD Stop-Service $Name (currently $($before.Status))"); $actions.Add("WOULD Start-Service $Name") }
                'Stop'    { $actions.Add("WOULD Stop-Service $Name (currently $($before.Status))") }
                'Start'   { $actions.Add("WOULD Start-Service $Name (currently $($before.Status))") }
            }
            if ($StartType) {
                $actions.Add("WOULD Set-Service $Name -StartupType $StartType (currently $($before.StartType))")
            }
            return [PSCustomObject]@{
                Found = $true; Error = $null
                Before = $before; After = $before
                Applied = $false; Actions = $actions; Errors = $errors
            }
        }

        # Mutating path
        try {
            if ($StartType) {
                $mapped = switch ($StartType) {
                    'AutomaticDelayed' { 'Automatic' }   # delayed is a separate flag; see below
                    default            { $StartType }
                }
                Set-Service -Name $Name -StartupType $mapped -ErrorAction Stop
                $actions.Add("Set-Service -StartupType $StartType")

                # Handle delayed-autostart via sc.exe (no native cmdlet)
                if ($StartType -eq 'AutomaticDelayed') {
                    $null = & sc.exe config $Name start= delayed-auto 2>&1
                    $actions.Add("sc config $Name start= delayed-auto")
                }
            }

            switch ($Operation) {
                'Restart' {
                    if ($svc.Status -ne 'Stopped') {
                        Stop-Service -Name $Name -Force -ErrorAction Stop
                        $actions.Add("Stop-Service $Name")
                    }
                    Start-Service -Name $Name -ErrorAction Stop
                    $actions.Add("Start-Service $Name")
                }
                'Stop' {
                    if ($svc.Status -ne 'Stopped') {
                        Stop-Service -Name $Name -Force -ErrorAction Stop
                        $actions.Add("Stop-Service $Name")
                    } else {
                        $actions.Add("Already stopped, no action")
                    }
                }
                'Start' {
                    if ($svc.Status -ne 'Running') {
                        Start-Service -Name $Name -ErrorAction Stop
                        $actions.Add("Start-Service $Name")
                    } else {
                        $actions.Add("Already running, no action")
                    }
                }
            }
        } catch {
            $errors.Add($_.Exception.Message)
        }

        # Post-state
        $svc2 = Get-Service -Name $Name -ErrorAction SilentlyContinue
        $after = [PSCustomObject]@{
            Status    = if ($svc2) { $svc2.Status.ToString() } else { 'Unknown' }
            StartType = if ($svc2) { $svc2.StartType.ToString() } else { 'Unknown' }
        }

        return [PSCustomObject]@{
            Found = $true; Error = $null
            Before = $before; After = $after
            Applied = $true; Actions = $actions; Errors = $errors
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block `
                -ArgumentList $Name, $Operation, $StartType, $Apply.IsPresent

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if (-not $data.Found) {
        & $add "Service '$Name'" 'FAIL' $data.Error 'Lookup'
        return $results
    }

    if (-not $data.Applied) {
        & $add 'Mode' 'WARN' 'DRY-RUN — pass -Apply to actually make changes.' 'Plan'
    } else {
        & $add 'Mode' 'INFO' 'APPLIED — mutations were made.' 'Plan'
    }

    & $add 'Before' 'INFO' "Status=$($data.Before.Status) StartType=$($data.Before.StartType)" 'State'
    foreach ($a in $data.Actions) { & $add $a 'INFO' '-' 'Actions' }
    foreach ($e in $data.Errors)  { & $add 'Error' 'ERROR' $e 'Actions' }

    if ($data.Applied) {
        $postStatus = if ($data.After.Status -eq 'Running') { 'OK' }
                      elseif ($data.After.Status -eq 'Stopped' -and $Operation -eq 'Stop') { 'OK' }
                      else { 'FAIL' }
        & $add 'After' $postStatus "Status=$($data.After.Status) StartType=$($data.After.StartType)" 'State'
    }

    return $results
}
