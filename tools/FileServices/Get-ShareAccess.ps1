# Get-ShareAccess.ps1
# For a server + share, report: share existence, share-level ACL, NTFS ACL on
# the share root, and (if -User given) whether that user is granted access by
# any identity on that root path.
#
# Use case: "I can't access \\server\share" — show share ACL vs NTFS ACL in one view.

function Get-ShareAccess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Share,
        [string]$User
    )

    $target = $TargetInfo.Target

    $block = {
        param($Share, $User)

        $out = [ordered]@{
            Share      = $Share
            Found      = $false
            SharePath  = $null
            Description= $null
            SharePerms = @()
            NtfsAces   = @()
            UserHit    = $null
            Error      = $null
        }

        try {
            $s = Get-SmbShare -Name $Share -ErrorAction Stop
            $out.Found       = $true
            $out.SharePath   = $s.Path
            $out.Description = $s.Description

            $out.SharePerms = Get-SmbShareAccess -Name $Share -ErrorAction Stop |
                Select-Object AccountName, AccessRight, AccessControlType

            if (Test-Path $s.Path) {
                $acl = Get-Acl -Path $s.Path -ErrorAction Stop
                $out.NtfsAces = $acl.Access | ForEach-Object {
                    [PSCustomObject]@{
                        Identity   = $_.IdentityReference.Value
                        Rights     = $_.FileSystemRights.ToString()
                        Type       = $_.AccessControlType.ToString()
                        Inherited  = $_.IsInherited
                        AppliesTo  = $_.InheritanceFlags.ToString()
                    }
                }
            } else {
                $out.Error = "Share path '$($s.Path)' not found on $env:COMPUTERNAME"
            }

            # Cheap user-hit check: user SID matches an ACE identity, OR a group
            # the user is a direct member of appears. (Not a true effective-access
            # calculation — nested groups and deny ACEs are NOT evaluated.)
            if ($User -and $out.Found) {
                $hits = @()
                $userSid = $null
                try {
                    $nt = New-Object System.Security.Principal.NTAccount($User)
                    $userSid = $nt.Translate([System.Security.Principal.SecurityIdentifier]).Value
                } catch {}

                $allAces = @()
                $allAces += $out.SharePerms | ForEach-Object { [PSCustomObject]@{ Source='Share'; Identity=$_.AccountName; Rights=$_.AccessRight; Type=$_.AccessControlType } }
                $allAces += $out.NtfsAces   | ForEach-Object { [PSCustomObject]@{ Source='NTFS';  Identity=$_.Identity;    Rights=$_.Rights;     Type=$_.Type } }

                foreach ($ace in $allAces) {
                    $match = $false
                    if ($ace.Identity -eq $User) { $match = $true }
                    try {
                        $translated = (New-Object System.Security.Principal.NTAccount($ace.Identity)).Translate([System.Security.Principal.SecurityIdentifier]).Value
                        if ($userSid -and $translated -eq $userSid) { $match = $true }
                    } catch {}
                    if ($match) { $hits += $ace }
                }
                $out.UserHit = $hits
            }
        } catch {
            $out.Error = $_.Exception.Message
        }

        return [PSCustomObject]$out
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Share, $User

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if (-not $data.Found) {
        $msg = if ($data.Error) { $data.Error } else { "Share '$Share' not found on $target" }
        & $add 'Share lookup' 'FAIL' $msg 'Share'
        return $results
    }

    & $add 'Share name' 'INFO' "$Share -> $($data.SharePath)" 'Share'
    if ($data.Description) { & $add 'Description' 'INFO' $data.Description 'Share' }

    foreach ($p in $data.SharePerms) {
        $st = if ($p.AccessControlType -eq 'Deny') { 'FAIL' } else { 'INFO' }
        & $add "SMB: $($p.AccountName)" $st "$($p.AccessRight) ($($p.AccessControlType))" 'Share Permissions'
    }

    foreach ($a in $data.NtfsAces) {
        $st = if ($a.Type -eq 'Deny') { 'WARN' } else { 'INFO' }
        $inheritTag = if ($a.Inherited) { 'inherited' } else { 'explicit' }
        & $add "NTFS: $($a.Identity)" $st "$($a.Rights) ($($a.Type), $inheritTag)" 'NTFS Permissions'
    }

    if ($User) {
        if ($data.UserHit -and $data.UserHit.Count -gt 0) {
            $denies = @($data.UserHit | Where-Object Type -eq 'Deny')
            $allows = @($data.UserHit | Where-Object Type -eq 'Allow')
            if ($denies.Count -gt 0) {
                & $add "User: $User (direct)" 'FAIL' "Explicit deny ACE(s) match this user" 'User Access'
                foreach ($h in $denies) { & $add "  Deny via $($h.Source)" 'FAIL' "$($h.Identity) -> $($h.Rights)" 'User Access' }
            } elseif ($allows.Count -gt 0) {
                & $add "User: $User (direct)" 'OK' "$($allows.Count) direct allow ACE(s) match" 'User Access'
                foreach ($h in $allows) { & $add "  Allow via $($h.Source)" 'INFO' "$($h.Identity) -> $($h.Rights)" 'User Access' }
            }
        } else {
            $msg = "No ACE directly matches '$User'. Access may still be granted via nested group membership - run 'whoami /groups' on their session, or use 'icacls /findsid' on the path."
            & $add "User: $User (direct)" 'WARN' $msg 'User Access'
        }
    }

    return $results
}
