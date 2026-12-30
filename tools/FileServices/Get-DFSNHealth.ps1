# Get-DFSNHealth.ps1
# For a DFS namespace (e.g. \\contoso.local\shared), enumerate every folder and
# list its targets with state (Online / Offline). Flags offline targets as FAIL
# and folders with no online targets as critical.
#
# Use case: "DFS path \\contoso\shared\team is empty / inaccessible."
#
# Needs DFSN cmdlets (RSAT File-Services tools) on the box this runs from.
# The -Namespace is the UNC root, not a server — DFS calls are domain-aware.

function Get-DFSNHealth {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Namespace
    )

    $target = $TargetInfo.Target

    $block = {
        param($Namespace)

        if (-not (Get-Command Get-DfsnFolder -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error = "DFSN cmdlets not available. Install RSAT: File-Services Tools (DFSN module)."; Folders = @() }
        }

        $folders = @()
        try {
            $all = Get-DfsnFolder -Path "$Namespace\*" -ErrorAction Stop
            foreach ($f in $all) {
                $targets = Get-DfsnFolderTarget -Path $f.Path -ErrorAction SilentlyContinue |
                    Select-Object TargetPath, State, ReferralPriorityClass, ReferralPriorityRank
                $folders += [PSCustomObject]@{
                    Path    = $f.Path
                    State   = $f.State.ToString()
                    Targets = $targets
                }
            }
            return [PSCustomObject]@{ Error = $null; Folders = $folders }
        } catch {
            return [PSCustomObject]@{ Error = $_.Exception.Message; Folders = @() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Namespace

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) {
        & $add 'DFSN enumeration' 'ERROR' $data.Error 'Collection'
        return $results
    }

    if (-not $data.Folders -or $data.Folders.Count -eq 0) {
        & $add $Namespace 'WARN' "No folders found under $Namespace" 'Namespace'
        return $results
    }

    & $add $Namespace 'INFO' "$($data.Folders.Count) folders under namespace" 'Namespace'

    foreach ($f in $data.Folders) {
        $targets = @($f.Targets)
        $online  = @($targets | Where-Object { $_.State -eq 'Online' })
        $offline = @($targets | Where-Object { $_.State -ne 'Online' })

        if ($targets.Count -eq 0) {
            & $add $f.Path 'FAIL' 'No folder targets configured' 'Folders'
            continue
        }
        if ($online.Count -eq 0) {
            & $add $f.Path 'FAIL' "All $($targets.Count) targets offline" 'Folders'
        } elseif ($offline.Count -gt 0) {
            & $add $f.Path 'WARN' "$($online.Count) online, $($offline.Count) offline: $($offline.TargetPath -join ', ')" 'Folders'
        } else {
            & $add $f.Path 'OK' "$($online.Count) targets, all online: $($online.TargetPath -join ', ')" 'Folders'
        }
    }

    return $results
}
