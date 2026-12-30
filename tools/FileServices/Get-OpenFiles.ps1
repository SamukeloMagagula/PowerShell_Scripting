# Get-OpenFiles.ps1
# Open SMB files on the target. Filter by -User, -ClientComputer, or -PathLike.
# Use case: "I can't save, someone has the file locked" — find who.

function Get-OpenFiles {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [string]$User,
        [string]$ClientComputer,
        [string]$PathLike,
        [int]$Limit = 50
    )

    $target = $TargetInfo.Target

    $block = {
        param($User, $ClientComputer, $PathLike, $Limit)
        try {
            $open = Get-SmbOpenFile -ErrorAction Stop
            if ($User)           { $open = $open | Where-Object { $_.ClientUserName -like "*$User*" } }
            if ($ClientComputer) { $open = $open | Where-Object { $_.ClientComputerName -like "*$ClientComputer*" } }
            if ($PathLike)       { $open = $open | Where-Object { $_.Path -like "*$PathLike*" } }
            $rows = $open |
                Select-Object @{N='FileId';E={$_.FileId}},
                              @{N='Path';E={$_.Path}},
                              @{N='ShareRelativePath';E={$_.ShareRelativePath}},
                              @{N='User';E={$_.ClientUserName}},
                              @{N='Client';E={$_.ClientComputerName}},
                              @{N='Session';E={$_.SessionId}} |
                Select-Object -First $Limit
            return [PSCustomObject]@{ Rows = $rows; Total = @($open).Count; Error = $null }
        } catch {
            return [PSCustomObject]@{ Rows = @(); Total = 0; Error = $_.Exception.Message }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $User, $ClientComputer, $PathLike, $Limit

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) {
        & $add 'Open files lookup' 'ERROR' $data.Error 'Collection'
        return $results
    }

    $filterDesc = @()
    if ($User)           { $filterDesc += "User~'$User'" }
    if ($ClientComputer) { $filterDesc += "Client~'$ClientComputer'" }
    if ($PathLike)       { $filterDesc += "Path~'$PathLike'" }
    $filterTag = if ($filterDesc.Count) { ' (filter: ' + ($filterDesc -join ', ') + ')' } else { '' }

    & $add "Open files${filterTag}" 'INFO' "$($data.Total) open handle(s), showing first $Limit" 'Summary'

    foreach ($r in $data.Rows) {
        $name  = $r.Path
        $notes = "User=$($r.User) Client=$($r.Client) Session=$($r.Session) FileId=$($r.FileId)"
        & $add $name 'INFO' $notes 'Open Files'
    }

    return $results
}
