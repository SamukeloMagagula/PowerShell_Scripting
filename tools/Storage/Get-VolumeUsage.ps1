# Get-VolumeUsage.ps1
# Volumes + free %, plus top N folders consuming space on the fullest volume.

function Get-VolumeUsage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$TopFolders = 10,
        [int]$WarnPct = 80,
        [int]$FailPct = 90
    )

    $target = $TargetInfo.Target

    $block = {
        param($TopFolders)
        $out = [ordered]@{}
        $out.Volumes = Get-Volume -ErrorAction SilentlyContinue |
            Where-Object { $_.DriveLetter -and $_.Size -gt 0 } |
            ForEach-Object {
                $used = $_.Size - $_.SizeRemaining
                [PSCustomObject]@{
                    Drive   = $_.DriveLetter
                    SizeGB  = [math]::Round($_.Size / 1GB, 2)
                    FreeGB  = [math]::Round($_.SizeRemaining / 1GB, 2)
                    UsedPct = if ($_.Size) { [math]::Round(($used / $_.Size) * 100, 1) } else { 0 }
                    FS      = $_.FileSystem
                }
            }
        # Deepest offender
        $worst = $out.Volumes | Sort-Object UsedPct -Descending | Select-Object -First 1
        $out.TopFolders = @()
        if ($worst) {
            $root = "$($worst.Drive):\"
            try {
                $out.TopFolders = Get-ChildItem $root -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    $size = 0
                    try { $size = (Get-ChildItem $_.FullName -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum } catch {}
                    [PSCustomObject]@{ Path = $_.FullName; SizeGB = [math]::Round(($size / 1GB), 2) }
                } | Sort-Object SizeGB -Descending | Select-Object -First $TopFolders
            } catch {}
        }
        return [PSCustomObject]$out
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $TopFolders

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    foreach ($v in $data.Volumes) {
        $st = if ($v.UsedPct -ge $FailPct) { 'FAIL' } elseif ($v.UsedPct -ge $WarnPct) { 'WARN' } else { 'OK' }
        & $add "Volume $($v.Drive):" $st "$($v.UsedPct)% used ($($v.FreeGB) GB free of $($v.SizeGB) GB, $($v.FS))" 'Volumes'
    }

    foreach ($f in $data.TopFolders) {
        & $add $f.Path 'INFO' "$($f.SizeGB) GB" 'Top Folders (fullest volume)'
    }
    return $results
}
