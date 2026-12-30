# Get-LocalAdmins.ps1
# Members of local Administrators. Flag excess membership.

function Get-LocalAdmins {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$WarnCount = 5
    )

    $target = $TargetInfo.Target

    $block = {
        try {
            $m = Get-LocalGroupMember -Group Administrators -ErrorAction Stop
            return [PSCustomObject]@{ Error=$null; Members=$m }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Members=@() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'Local Admins' 'ERROR' $data.Error 'Collection'; return $results }

    $count = @($data.Members).Count
    $st = if ($count -gt $WarnCount) { 'WARN' } else { 'OK' }
    & $add 'Count' $st "$count members" 'Summary'
    foreach ($m in $data.Members) {
        & $add $m.Name 'INFO' "Class=$($m.ObjectClass) Source=$($m.PrincipalSource)" 'Members'
    }
    return $results
}
