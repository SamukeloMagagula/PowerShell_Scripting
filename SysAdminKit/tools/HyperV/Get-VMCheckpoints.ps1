# Get-VMCheckpoints.ps1
# Checkpoints older than -Days (red flag for performance).

function Get-VMCheckpoints {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$Days = 3
    )

    $target = $TargetInfo.Target

    $block = {
        param($Days)
        if (-not (Get-Command Get-VMSnapshot -ErrorAction SilentlyContinue)) { return [PSCustomObject]@{ Error='Hyper-V module not installed.'; Rows=@() } }
        try {
            $cutoff = (Get-Date).AddDays(-$Days)
            $rows = Get-VM | ForEach-Object { Get-VMSnapshot -VMName $_.Name -ErrorAction SilentlyContinue } |
                Select-Object VMName, Name, SnapshotType, CreationTime, ParentSnapshotName
            return [PSCustomObject]@{ Error=$null; Rows=$rows; Cutoff=$cutoff }
        } catch { return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() } }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Days

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }
    if ($data.Error) { & $add 'Checkpoints' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($r in $data.Rows) {
        $age = [int]((Get-Date) - $r.CreationTime).TotalDays
        $st = if ($age -gt $Days) { 'WARN' } else { 'OK' }
        & $add "$($r.VMName) / $($r.Name)" $st "Age=${age}d Type=$($r.SnapshotType) Created=$($r.CreationTime)" 'Checkpoints'
    }
    return $results
}
