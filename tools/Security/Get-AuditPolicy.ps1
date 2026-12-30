# Get-AuditPolicy.ps1
# auditpol /get /category:* wrapped in a readable form.

function Get-AuditPolicy {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        $raw = & auditpol.exe /get /category:* 2>&1
        $rows = foreach ($line in $raw) {
            if ($line -match '^\s{2}(.+?)\s{2,}(No Auditing|Success|Failure|Success and Failure)') {
                [PSCustomObject]@{ Policy=$Matches[1].Trim(); Setting=$Matches[2] }
            }
        }
        return [PSCustomObject]@{ Error=$null; Rows=$rows }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    foreach ($r in $data.Rows) {
        $st = if ($r.Setting -eq 'No Auditing') { 'WARN' } else { 'INFO' }
        & $add $r.Policy $st $r.Setting 'Audit Policy'
    }
    return $results
}
