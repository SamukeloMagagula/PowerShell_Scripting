# Get-GroupMembers.ps1
# Group members with recursive expansion of nested groups.

function Get-GroupMembers {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Group,
        [switch]$Recursive
    )

    if (-not (Test-SysAdminADAvailable)) {
        return ,(New-SysAdminResult -Name 'ActiveDirectory module' -Status 'ERROR' -Notes 'Install RSAT: AD DS tools.' -Category 'Prerequisites' -Target $Group)
    }
    Import-Module ActiveDirectory -ErrorAction SilentlyContinue | Out-Null

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $Group)) }

    try {
        $g = Get-ADGroup $Group -Properties Description, GroupScope, GroupCategory -ErrorAction Stop
    } catch {
        & $add 'Group lookup' 'ERROR' $_.Exception.Message 'Group'
        return $results
    }

    & $add $g.Name 'INFO' "Scope=$($g.GroupScope) Category=$($g.GroupCategory) Desc=$($g.Description)" 'Group'

    $members = Get-ADGroupMember -Identity $Group -Recursive:$Recursive -ErrorAction SilentlyContinue |
        Sort-Object objectClass, Name
    & $add 'Member count' 'INFO' "$(@($members).Count) members ($( if ($Recursive) { 'recursive' } else { 'direct' }))" 'Summary'
    foreach ($m in $members) {
        & $add $m.Name 'INFO' "Class=$($m.objectClass) DN=$($m.distinguishedName)" 'Members'
    }
    return $results
}
