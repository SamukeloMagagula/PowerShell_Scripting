# Repair-ADUser.ps1
# Safe AD user remediations: unlock, enable, reset password.
# MUTATING — DRY-RUN unless -Apply.

function Repair-ADUser {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$User,
        [ValidateSet('Unlock','Enable','Disable','ForcePwdChange')][string]$Operation = 'Unlock',
        [switch]$Apply
    )

    if (-not (Test-SysAdminADAvailable)) {
        return ,(New-SysAdminResult -Name 'ActiveDirectory module' -Status 'ERROR' -Notes 'Install RSAT: AD DS tools.' -Category 'Prerequisites' -Target $User)
    }
    Import-Module ActiveDirectory -ErrorAction SilentlyContinue | Out-Null

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $User)) }

    try {
        $u = Get-ADUser $User -Properties LockedOut, Enabled, PasswordExpired -ErrorAction Stop
    } catch {
        & $add 'Lookup' 'ERROR' $_.Exception.Message 'User'
        return $results
    }

    & $add 'Before' 'INFO' "Enabled=$($u.Enabled) LockedOut=$($u.LockedOut) PwdExpired=$($u.PasswordExpired)" 'State'
    if (-not $Apply) { & $add 'Mode' 'WARN' "DRY-RUN - would $Operation on $User. Pass -Apply to actually make changes." 'Plan'; return $results }

    try {
        switch ($Operation) {
            'Unlock'         { Unlock-ADAccount -Identity $User; & $add 'Action' 'INFO' "Unlock-ADAccount $User" 'Actions' }
            'Enable'         { Enable-ADAccount -Identity $User; & $add 'Action' 'INFO' "Enable-ADAccount $User" 'Actions' }
            'Disable'        { Disable-ADAccount -Identity $User; & $add 'Action' 'INFO' "Disable-ADAccount $User" 'Actions' }
            'ForcePwdChange' { Set-ADUser -Identity $User -ChangePasswordAtLogon $true; & $add 'Action' 'INFO' "Set ChangePasswordAtLogon=true" 'Actions' }
        }
        $u2 = Get-ADUser $User -Properties LockedOut, Enabled, PasswordExpired -ErrorAction Stop
        & $add 'After' 'OK' "Enabled=$($u2.Enabled) LockedOut=$($u2.LockedOut) PwdExpired=$($u2.PasswordExpired)" 'State'
    } catch {
        & $add 'Action' 'ERROR' $_.Exception.Message 'Actions'
    }
    return $results
}
