# Get-IISState.ps1
# Sites + app pool state + worker process memory.

function Get-IISState {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Module -ListAvailable WebAdministration)) {
            return [PSCustomObject]@{ Error='WebAdministration module not available.'; Sites=@(); Pools=@(); W3wps=@() }
        }
        Import-Module WebAdministration -ErrorAction SilentlyContinue
        try {
            $sites = Get-Website | Select-Object Name, State, ApplicationPool, PhysicalPath,
                @{N='Bindings';E={($_.bindings.Collection | ForEach-Object { $_.bindingInformation }) -join ', '}}
            $pools = Get-ChildItem IIS:\AppPools | Select-Object Name, State,
                @{N='RecycleMinutes';E={$_.recycling.periodicRestart.time.TotalMinutes}},
                @{N='PipelineMode';E={$_.managedPipelineMode}},
                @{N='Identity';E={$_.processModel.identityType}}
            $w3wps = Get-Process w3wp -ErrorAction SilentlyContinue |
                Select-Object Id, @{N='WS_MB';E={[math]::Round($_.WorkingSet64/1MB,1)}}, StartTime,
                              @{N='AppPool';E={(& "$env:windir\System32\inetsrv\appcmd.exe" list wp /process.identifier:$($_.Id) /text:APPPOOL.NAME) -join ''}}
            return [PSCustomObject]@{ Error=$null; Sites=$sites; Pools=$pools; W3wps=$w3wps }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Sites=@(); Pools=@(); W3wps=@() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'IIS' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($s in $data.Sites) {
        $st = if ($s.State -eq 'Started') { 'OK' } else { 'FAIL' }
        & $add $s.Name $st "Pool=$($s.ApplicationPool) Bindings=$($s.Bindings) Path=$($s.PhysicalPath)" 'Sites'
    }
    foreach ($p in $data.Pools) {
        $st = if ($p.State -eq 'Started') { 'OK' } else { 'WARN' }
        & $add "AppPool: $($p.Name)" $st "$($p.State) $($p.PipelineMode) $($p.Identity) RecycleMin=$($p.RecycleMinutes)" 'App Pools'
    }
    foreach ($w in $data.W3wps) {
        & $add "w3wp PID=$($w.Id)" 'INFO' "$($w.WS_MB)MB started $($w.StartTime) pool=$($w.AppPool)" 'Worker Processes'
    }
    return $results
}
