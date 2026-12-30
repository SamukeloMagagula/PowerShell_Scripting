# Get-UserTroubles.ps1
# AD user triage — locked/disabled/expired, groups, last logon, bad pwd count.
# Runs against a Domain Controller (local AD module or implicit remoting).

function Get-UserTroubles {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$User,
        [string]$DomainController
    )

    if (-not (Test-SysAdminADAvailable)) {
        return ,(New-SysAdminResult -Name 'ActiveDirectory module' -Status 'ERROR' `
            -Notes 'RSAT ActiveDirectory module is not installed on this machine. Install RSAT: Active Directory DS-LDS tools.' `
            -Category 'Prerequisites' -Target $User)
    }

    Import-Module ActiveDirectory -ErrorAction SilentlyContinue | Out-Null

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $User)) }

    $getParams = @{
        Identity   = $User
        Properties = @(
            'DisplayName','Enabled','LockedOut','PasswordExpired','PasswordLastSet',
            'PasswordNeverExpires','AccountExpirationDate','LastLogonDate',
            'BadLogonCount','badPwdCount','WhenCreated','WhenChanged',
            'LockedOutTime','MemberOf','EmailAddress','Office','Title'
        )
        ErrorAction = 'Stop'
    }
    if ($DomainController) { $getParams.Server = $DomainController }

    try {
        $u = Get-ADUser @getParams
    } catch {
        & $add 'AD lookup' 'ERROR' "User '$User' not found or AD unreachable: $($_.Exception.Message)" 'Account'
        return $results
    }

    # Core account state
    & $add 'Display Name' 'INFO' $(if ($u.DisplayName) { $u.DisplayName } else { '-' }) 'Account'
    & $add 'Enabled'   ($(if ($u.Enabled) { 'OK' } else { 'FAIL' })) ([string]$u.Enabled) 'Account'
    & $add 'LockedOut' ($(if ($u.LockedOut) { 'FAIL' } else { 'OK' })) `
        $(if ($u.LockedOut) { "Locked at $($u.LockedOutTime)" } else { 'Not locked' }) 'Account'

    # Password
    if ($u.PasswordNeverExpires) {
        & $add 'Password Policy' 'WARN' 'Password set to never expire' 'Password'
    } else {
        & $add 'Password Policy' 'OK' 'Normal expiry policy' 'Password'
    }
    & $add 'Password Expired' ($(if ($u.PasswordExpired) { 'FAIL' } else { 'OK' })) `
        ([string]$u.PasswordExpired) 'Password'
    if ($u.PasswordLastSet) {
        $age = [int]((Get-Date) - $u.PasswordLastSet).TotalDays
        $ps = if ($age -gt 180) { 'WARN' } else { 'OK' }
        & $add 'Password Last Set' $ps "$($u.PasswordLastSet) ($age days ago)" 'Password'
    } else {
        & $add 'Password Last Set' 'WARN' 'Never set' 'Password'
    }
    & $add 'Bad Password Count' ($(if ($u.badPwdCount -gt 3) { 'WARN' } else { 'OK' })) `
        ([string]$u.badPwdCount) 'Password'

    # Expiration
    if ($u.AccountExpirationDate) {
        $exp = $u.AccountExpirationDate
        $es = if ($exp -lt (Get-Date)) { 'FAIL' } elseif ($exp -lt (Get-Date).AddDays(14)) { 'WARN' } else { 'OK' }
        & $add 'Account Expiry' $es "$exp" 'Account'
    } else {
        & $add 'Account Expiry' 'OK' 'No expiration set' 'Account'
    }

    # Last logon
    if ($u.LastLogonDate) {
        $age = [int]((Get-Date) - $u.LastLogonDate).TotalDays
        $ls = if ($age -gt 90) { 'WARN' } else { 'OK' }
        & $add 'Last Logon' $ls "$($u.LastLogonDate) ($age days ago)" 'Account'
    } else {
        & $add 'Last Logon' 'WARN' 'Never logged on (replicated value)' 'Account'
    }

    # Contact
    if ($u.EmailAddress) { & $add 'Email' 'INFO' $u.EmailAddress 'Contact' }
    if ($u.Office)       { & $add 'Office' 'INFO' $u.Office        'Contact' }
    if ($u.Title)        { & $add 'Title'  'INFO' $u.Title         'Contact' }

    # Groups
    try {
        $groups = $u.MemberOf | ForEach-Object {
            try { (Get-ADGroup $_).Name } catch { $_ }
        } | Sort-Object
        & $add 'Group Count' 'INFO' "$($groups.Count) groups" 'Groups'
        if ($groups) {
            & $add 'Groups' 'INFO' ($groups -join ', ') 'Groups'
        }
    } catch {
        & $add 'Groups' 'ERROR' "Failed to enumerate: $($_.Exception.Message)" 'Groups'
    }

    return $results
}
