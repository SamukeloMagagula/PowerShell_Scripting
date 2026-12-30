# Get-DiskIO.ps1
# Per-volume IOPS and latency from perf counters.

function Get-DiskIO {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$Samples = 3,
        [int]$Interval = 2
    )

    $target = $TargetInfo.Target

    $block = {
        param($Samples, $Interval)
        $counters = @(
            '\LogicalDisk(*)\Disk Reads/sec',
            '\LogicalDisk(*)\Disk Writes/sec',
            '\LogicalDisk(*)\Avg. Disk sec/Read',
            '\LogicalDisk(*)\Avg. Disk sec/Write'
        )
        try {
            $sam = Get-Counter -Counter $counters -SampleInterval $Interval -MaxSamples $Samples -ErrorAction Stop
            $agg = @{}
            foreach ($s in $sam.CounterSamples) {
                if ($s.InstanceName -in '_total','') { continue }
                $k = "{0}|{1}" -f $s.InstanceName, ($s.Path -replace '.*\\(.+)$','$1')
                if (-not $agg.ContainsKey($k)) { $agg[$k] = New-Object System.Collections.Generic.List[double] }
                $agg[$k].Add([double]$s.CookedValue)
            }
            $rows = foreach ($k in $agg.Keys) {
                $parts = $k -split '\|'
                [PSCustomObject]@{ Drive=$parts[0]; Counter=$parts[1]; Avg=[math]::Round(($agg[$k] | Measure-Object -Average).Average, 4) }
            }
            return [PSCustomObject]@{ Error=$null; Rows=$rows }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Samples, $Interval

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'Disk IO' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($r in $data.Rows | Sort-Object Drive, Counter) {
        $st = 'INFO'
        if ($r.Counter -like '*sec/Read*'  -and $r.Avg -gt 0.025) { $st = 'WARN' }
        if ($r.Counter -like '*sec/Write*' -and $r.Avg -gt 0.025) { $st = 'WARN' }
        & $add "$($r.Drive) $($r.Counter)" $st $r.Avg 'Disk IO'
    }
    return $results
}
