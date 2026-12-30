# Get-SCCMClientState.ps1
# ConfigMgr (SCCM/MECM) client service + last policy pull + cache state.

function Get-SCCMClientState {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        $out = [ordered]@{}
        $out.Service = Get-Service CcmExec -ErrorAction SilentlyContinue
        if (-not $out.Service) { return [PSCustomObject]@{ Error = 'CcmExec service not present (SCCM client not installed).' } }
        try {
            $client = Get-CimInstance -Namespace root\ccm -ClassName SMS_Client -ErrorAction Stop
            $out.ClientVersion = $client.ClientVersion
            $policy = Get-CimInstance -Namespace root\ccm\policy -ClassName CCM_Scheduler_History -ErrorAction SilentlyContinue |
                Where-Object { $_.ScheduleID -like '*RequestMachinePolicy*' } |
                Select-Object -First 1
            $out.LastPolicy = $policy.LastTriggerTime
        } catch { $out.Error = $_.Exception.Message }
        return [PSCustomObject]$out
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'SCCM client' 'ERROR' $data.Error 'Collection'; return $results }
    $st = if ($data.Service.Status -eq 'Running') { 'OK' } else { 'FAIL' }
    & $add 'CcmExec' $st $data.Service.Status 'Service'
    if ($data.ClientVersion) { & $add 'Client version' 'INFO' $data.ClientVersion 'Agent' }
    if ($data.LastPolicy)    { & $add 'Last policy pull' 'INFO' $data.LastPolicy  'Agent' }
    return $results
}
