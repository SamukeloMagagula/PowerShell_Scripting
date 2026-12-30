# Get-TopProcesses.ps1
# Top N processes by CPU and by working-set memory.

function Get-TopProcesses {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$TopN = 10,
        [int]$SampleSeconds = 2
    )

    $target = $TargetInfo.Target

    $block = {
        param($TopN, $SampleSeconds)
        # CPU time delta sampled over SampleSeconds
        $t0 = Get-Process | Select-Object Id, ProcessName, @{N='T';E={$_.TotalProcessorTime.TotalSeconds}}
        Start-Sleep -Seconds $SampleSeconds
        $t1 = Get-Process | Select-Object Id, ProcessName, @{N='T';E={$_.TotalProcessorTime.TotalSeconds}}, @{N='WS';E={$_.WorkingSet64}}
        $map0 = @{}
        foreach ($p in $t0) { $map0[$p.Id] = $p.T }
        $byCpu = foreach ($p in $t1) {
            if (-not $map0.ContainsKey($p.Id)) { continue }
            $delta = $p.T - $map0[$p.Id]
            [PSCustomObject]@{
                Id = $p.Id; Name = $p.ProcessName; CpuPct = [math]::Round(($delta / $SampleSeconds) * 100 / [Environment]::ProcessorCount, 1); WS_MB = [math]::Round($p.WS / 1MB, 1)
            }
        }
        $topCpu = $byCpu | Sort-Object CpuPct -Descending | Select-Object -First $TopN
        $topMem = $byCpu | Sort-Object WS_MB  -Descending | Select-Object -First $TopN
        return [PSCustomObject]@{ Cpu = $topCpu; Mem = $topMem }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $TopN, $SampleSeconds

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    foreach ($p in $data.Cpu) {
        $st = if ($p.CpuPct -ge 50) { 'WARN' } else { 'INFO' }
        & $add "$($p.Name) (PID $($p.Id))" $st "$($p.CpuPct)% CPU, $($p.WS_MB) MB" 'Top CPU'
    }
    foreach ($p in $data.Mem) {
        & $add "$($p.Name) (PID $($p.Id))" 'INFO' "$($p.WS_MB) MB, $($p.CpuPct)% CPU" 'Top Memory'
    }
    return $results
}
