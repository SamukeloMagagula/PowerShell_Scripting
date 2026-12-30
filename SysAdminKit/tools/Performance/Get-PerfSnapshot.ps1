# Get-PerfSnapshot.ps1
# Get-Counter sample of key perf counters: CPU, memory, disk queue, network.

function Get-PerfSnapshot {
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
            '\Processor(_Total)\% Processor Time',
            '\Memory\Available MBytes',
            '\Memory\% Committed Bytes In Use',
            '\PhysicalDisk(_Total)\Avg. Disk Queue Length',
            '\PhysicalDisk(_Total)\% Disk Time',
            '\Network Interface(*)\Bytes Total/sec'
        )
        try {
            $sam = Get-Counter -Counter $counters -SampleInterval $Interval -MaxSamples $Samples -ErrorAction Stop
            $avg = @{}
            foreach ($s in $sam.CounterSamples) {
                $key = $s.Path
                if (-not $avg.ContainsKey($key)) { $avg[$key] = New-Object System.Collections.Generic.List[double] }
                $avg[$key].Add([double]$s.CookedValue)
            }
            $rows = foreach ($k in $avg.Keys) {
                $vals = $avg[$k]
                [PSCustomObject]@{ Counter=$k; Avg=[math]::Round(($vals | Measure-Object -Average).Average, 2) }
            }
            return [PSCustomObject]@{ Error=$null; Rows=$rows }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Samples, $Interval

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'Perf snapshot' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($r in $data.Rows) {
        $st = 'INFO'
        if ($r.Counter -like '*Processor Time*' -and $r.Avg -gt 80) { $st = 'WARN' }
        if ($r.Counter -like '*Disk Queue*'     -and $r.Avg -gt 2 ) { $st = 'WARN' }
        if ($r.Counter -like '*Committed Bytes*' -and $r.Avg -gt 85) { $st = 'WARN' }
        & $add $r.Counter $st $r.Avg 'Counters'
    }
    return $results
}
