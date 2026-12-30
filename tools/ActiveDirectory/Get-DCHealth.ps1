# Get-DCHealth.ps1
# dcdiag summary + key tests. Runs on a DC (or targets one via remoting).

function Get-DCHealth {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Command dcdiag -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error='dcdiag not found. Run on a DC or RSAT-enabled admin box.'; Tests=@() }
        }
        $output = & dcdiag.exe /q 2>&1 | Out-String
        $failed = @()
        foreach ($line in ($output -split "`r?`n")) {
            if ($line -match 'failed test\s+(\S+)') { $failed += $Matches[1] }
        }
        $full = & dcdiag.exe 2>&1 | Out-String
        # Pick header lines for a summary
        $tests = @()
        foreach ($line in ($full -split "`r?`n")) {
            if ($line -match '^\s*(passed|failed) test\s+(\S+)') {
                $tests += [PSCustomObject]@{ Test=$Matches[2]; Result=$Matches[1] }
            }
        }
        return [PSCustomObject]@{ Error=$null; Failed=$failed; Tests=$tests }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'dcdiag' 'ERROR' $data.Error 'Collection'; return $results }

    $fail = @($data.Failed).Count
    $st = if ($fail -eq 0) { 'OK' } else { 'FAIL' }
    & $add 'dcdiag overall' $st "$fail failed tests" 'Summary'
    foreach ($t in $data.Tests) {
        $ts = if ($t.Result -eq 'passed') { 'OK' } else { 'FAIL' }
        & $add $t.Test $ts $t.Result 'Tests'
    }
    return $results
}
