# Get-WSBStatus.ps1
# Windows Server Backup last job state.

function Get-WSBStatus {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Command Get-WBSummary -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error='Windows Server Backup cmdlets not available. Install the WindowsServerBackup feature.' }
        }
        try {
            $sum = Get-WBSummary -ErrorAction Stop
            return [PSCustomObject]@{ Error=$null; Summary=$sum }
        } catch { return [PSCustomObject]@{ Error=$_.Exception.Message } }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'WSB' 'ERROR' $data.Error 'Collection'; return $results }
    $s = $data.Summary
    $st = if ($s.LastBackupResultHR -eq 0) { 'OK' } else { 'FAIL' }
    & $add 'Last backup' $st "Time=$($s.LastBackupTime) HR=0x$('{0:X}' -f $s.LastBackupResultHR)" 'Backup'
    if ($s.NextBackupTime) { & $add 'Next scheduled' 'INFO' $s.NextBackupTime 'Backup' }
    return $results
}
