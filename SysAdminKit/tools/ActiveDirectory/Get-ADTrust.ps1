# Get-ADTrust.ps1
# All trusts + nltest verification of each.

function Get-ADTrust {
    [CmdletBinding()]
    param()

    if (-not (Test-SysAdminADAvailable)) {
        return ,(New-SysAdminResult -Name 'ActiveDirectory module' -Status 'ERROR' -Notes 'Install RSAT: AD DS tools.' -Category 'Prerequisites' -Target 'Trusts')
    }
    Import-Module ActiveDirectory -ErrorAction SilentlyContinue | Out-Null

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target 'Trusts')) }

    try {
        $trusts = Get-ADTrust -Filter * -ErrorAction Stop
    } catch {
        & $add 'Trust lookup' 'ERROR' $_.Exception.Message 'Collection'
        return $results
    }

    if (-not $trusts) { & $add 'Trusts' 'INFO' 'No trusts defined' 'Summary'; return $results }

    foreach ($t in $trusts) {
        $verify = & nltest.exe "/sc_verify:$($t.Name)" 2>&1 | Out-String
        $ok = $verify -match 'Trust Verification Status = NERR_Success'
        $st = if ($ok) { 'OK' } else { 'FAIL' }
        & $add $t.Name $st "Direction=$($t.Direction) Type=$($t.TrustType) Verify=$ok" 'Trusts'
    }
    return $results
}
