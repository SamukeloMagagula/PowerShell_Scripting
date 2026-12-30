# Test-BackupAge.ps1
# RPO check. Takes a last-backup DateTime from caller or detects from WSB, flags red/amber by hours-ago.

function Test-BackupAge {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [datetime]$LastBackup,
        [int]$WarnHours = 24,
        [int]$FailHours = 48
    )

    $target = $TargetInfo.Target

    # Auto-detect from WSB when caller omits -LastBackup
    if (-not $LastBackup) {
        $block = {
            if (Get-Command Get-WBSummary -ErrorAction SilentlyContinue) { (Get-WBSummary).LastBackupTime } else { $null }
        }
        $LastBackup = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block
    }

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if (-not $LastBackup) { & $add 'Backup age' 'ERROR' 'No LastBackup supplied and WSB did not return one.' 'Collection'; return $results }

    $age = (Get-Date) - $LastBackup
    $st = if ($age.TotalHours -ge $FailHours) { 'FAIL' } elseif ($age.TotalHours -ge $WarnHours) { 'WARN' } else { 'OK' }
    & $add 'Last backup' $st "$LastBackup ($([int]$age.TotalHours)h ago)" 'RPO'
    return $results
}
