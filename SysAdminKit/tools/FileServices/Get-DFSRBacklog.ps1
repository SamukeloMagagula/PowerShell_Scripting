# Get-DFSRBacklog.ps1
# For every DFSR replication group on the target, measure backlog TO each
# downstream partner. Flags any replicated folder with backlog > threshold.
#
# Use case: "DFSR replication is behind / users seeing stale files."
# Runs on a DFSR member — $Target is the SENDER side.

function Get-DFSRBacklog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$WarnThreshold = 100,
        [int]$FailThreshold = 1000
    )

    $target = $TargetInfo.Target

    $block = {
        param($WarnThreshold, $FailThreshold)

        if (-not (Get-Command Get-DfsrMembership -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error = "DFSR cmdlets not available. Install RSAT: File-Services Tools (DFSR module)."; Rows = @() }
        }

        try {
            $mems = Get-DfsrMembership -ComputerName $env:COMPUTERNAME -ErrorAction Stop |
                Where-Object Enabled -eq $true
        } catch {
            return [PSCustomObject]@{ Error = $_.Exception.Message; Rows = @() }
        }

        $rows = @()
        foreach ($m in $mems) {
            # Find downstream partners in the same replication group + folder
            try {
                $partners = Get-DfsrMembership -GroupName $m.GroupName -FolderName $m.FolderName -ErrorAction Stop |
                    Where-Object { $_.ComputerName -ne $env:COMPUTERNAME -and $_.Enabled }
            } catch {
                $partners = @()
            }
            foreach ($p in $partners) {
                $backlog = $null; $err = $null
                try {
                    $b = Get-DfsrBacklog -GroupName $m.GroupName -FolderName $m.FolderName `
                                          -SourceComputerName $env:COMPUTERNAME `
                                          -DestinationComputerName $p.ComputerName `
                                          -Verbose:$false -ErrorAction Stop
                    $backlog = @($b).Count
                } catch {
                    $err = $_.Exception.Message
                }
                $rows += [PSCustomObject]@{
                    Group       = $m.GroupName
                    Folder      = $m.FolderName
                    FromHost    = $env:COMPUTERNAME
                    ToHost      = $p.ComputerName
                    BacklogFiles= $backlog
                    Error       = $err
                }
            }
        }
        return [PSCustomObject]@{ Error = $null; Rows = $rows }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $WarnThreshold, $FailThreshold

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) {
        & $add 'DFSR backlog' 'ERROR' $data.Error 'Collection'
        return $results
    }

    if (-not $data.Rows -or @($data.Rows).Count -eq 0) {
        & $add 'DFSR membership' 'INFO' 'No enabled DFSR memberships with downstream partners on this server.' 'Summary'
        return $results
    }

    foreach ($r in $data.Rows) {
        $name = "$($r.Group) / $($r.Folder) -> $($r.ToHost)"
        if ($r.Error) {
            & $add $name 'ERROR' $r.Error 'Backlog'
            continue
        }
        $st = if ($r.BacklogFiles -ge $FailThreshold) { 'FAIL' }
              elseif ($r.BacklogFiles -ge $WarnThreshold) { 'WARN' }
              else { 'OK' }
        & $add $name $st "$($r.BacklogFiles) files pending from $($r.FromHost)" 'Backlog'
    }

    return $results
}
