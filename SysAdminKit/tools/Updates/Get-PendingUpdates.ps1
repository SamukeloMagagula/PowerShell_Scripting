# Get-PendingUpdates.ps1
# Updates offered by Windows Update agent (not installed yet).

function Get-PendingUpdates {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        try {
            $session  = New-Object -ComObject Microsoft.Update.Session
            $searcher = $session.CreateUpdateSearcher()
            $result   = $searcher.Search("IsInstalled=0 and IsHidden=0")
            $rows = foreach ($u in $result.Updates) {
                [PSCustomObject]@{
                    Title     = $u.Title
                    Severity  = $u.MsrcSeverity
                    SizeMB    = [math]::Round($u.MaxDownloadSize / 1MB, 1)
                    KB        = ($u.KBArticleIDs -join ', ')
                    IsCritical= ($u.AutoSelectOnWebSites -or $u.MsrcSeverity -eq 'Critical')
                }
            }
            return [PSCustomObject]@{ Error=$null; Rows=$rows }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'Pending updates' 'ERROR' $data.Error 'Collection'; return $results }

    $total = @($data.Rows).Count
    $crit  = @($data.Rows | Where-Object IsCritical).Count
    $st = if ($crit -gt 0) { 'FAIL' } elseif ($total -gt 0) { 'WARN' } else { 'OK' }
    & $add 'Pending updates' $st "$total pending ($crit critical)" 'Summary'
    foreach ($r in $data.Rows) {
        $rs = if ($r.IsCritical) { 'FAIL' } elseif ($r.Severity -eq 'Important') { 'WARN' } else { 'INFO' }
        & $add $r.Title $rs "KB=$($r.KB) Severity=$($r.Severity) Size=$($r.SizeMB)MB" 'Updates'
    }
    return $results
}
