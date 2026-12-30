# Get-AzureBackupStatus.ps1
# MARS agent last-backup state via OBRecoverableItem / OBPolicy.

function Get-AzureBackupStatus {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        $modPath = 'C:\Program Files\Microsoft Azure Recovery Services Agent\bin\Modules\MSOnlineBackup'
        if (Test-Path $modPath) { Import-Module $modPath -ErrorAction SilentlyContinue }
        if (-not (Get-Command Get-OBPolicy -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error='Azure Backup (MARS) PowerShell module not available.' }
        }
        try {
            $policy = Get-OBPolicy -ErrorAction Stop
            $sched  = Get-OBSchedule -Policy $policy -ErrorAction SilentlyContinue
            return [PSCustomObject]@{ Error=$null; Policy=$policy; Schedule=$sched }
        } catch { return [PSCustomObject]@{ Error=$_.Exception.Message } }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'Azure Backup (MARS)' 'ERROR' $data.Error 'Collection'; return $results }

    & $add 'Policy' 'INFO' "State=$($data.Policy.State) Retention=$($data.Policy.PolicyRetention)" 'MARS'
    if ($data.Schedule) { & $add 'Schedule' 'INFO' "Times=$($data.Schedule.ScheduleRunTimes -join ', ')" 'MARS' }
    return $results
}
