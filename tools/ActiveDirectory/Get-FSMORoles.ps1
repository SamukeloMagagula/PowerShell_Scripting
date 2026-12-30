# Get-FSMORoles.ps1
# Who holds each FSMO role (forest + domain), and PDC time sync status.

function Get-FSMORoles {
    [CmdletBinding()]
    param()

    if (-not (Test-SysAdminADAvailable)) {
        return ,(New-SysAdminResult -Name 'ActiveDirectory module' -Status 'ERROR' -Notes 'Install RSAT: AD DS tools.' -Category 'Prerequisites' -Target 'FSMO')
    }
    Import-Module ActiveDirectory -ErrorAction SilentlyContinue | Out-Null

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target 'FSMO')) }

    try {
        $forest = Get-ADForest -ErrorAction Stop
        $domain = Get-ADDomain -ErrorAction Stop
        & $add 'SchemaMaster'        'OK' $forest.SchemaMaster              'Forest Roles'
        & $add 'DomainNamingMaster'  'OK' $forest.DomainNamingMaster        'Forest Roles'
        & $add 'PDCEmulator'         'OK' $domain.PDCEmulator               'Domain Roles'
        & $add 'RIDMaster'           'OK' $domain.RIDMaster                 'Domain Roles'
        & $add 'InfrastructureMaster' 'OK' $domain.InfrastructureMaster     'Domain Roles'
    } catch {
        & $add 'FSMO lookup' 'ERROR' $_.Exception.Message 'Collection'
    }
    return $results
}
