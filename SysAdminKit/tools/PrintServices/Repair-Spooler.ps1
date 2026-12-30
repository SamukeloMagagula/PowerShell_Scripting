# Repair-Spooler.ps1
# Stop spooler, clear %systemroot%\System32\spool\PRINTERS, start spooler.
# MUTATING — DRY-RUN unless -Apply.

function Repair-Spooler {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [switch]$Apply
    )

    $target = $TargetInfo.Target

    $block = {
        param($Apply)
        $spoolDir = "$env:SystemRoot\System32\spool\PRINTERS"
        $files = Get-ChildItem $spoolDir -ErrorAction SilentlyContinue
        $plan = @("Stop-Service Spooler -Force", "Remove $($files.Count) files from $spoolDir", "Start-Service Spooler")
        if (-not $Apply) {
            return [PSCustomObject]@{ Applied=$false; FileCount=$files.Count; Plan=$plan; Error=$null }
        }
        try {
            Stop-Service Spooler -Force -ErrorAction Stop
            foreach ($f in $files) { Remove-Item $f.FullName -Force -ErrorAction SilentlyContinue }
            Start-Service Spooler -ErrorAction Stop
            return [PSCustomObject]@{ Applied=$true; FileCount=$files.Count; Plan=$plan; Error=$null }
        } catch {
            return [PSCustomObject]@{ Applied=$true; FileCount=$files.Count; Plan=$plan; Error=$_.Exception.Message }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Apply.IsPresent

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    & $add 'Mode' $(if ($data.Applied) { 'INFO' } else { 'WARN' }) $(if ($data.Applied) { 'APPLIED' } else { 'DRY-RUN — pass -Apply' }) 'Plan'
    & $add 'Spool files' 'INFO' "$($data.FileCount) files in spool directory" 'State'
    foreach ($p in $data.Plan) { & $add $p 'INFO' '-' 'Actions' }
    if ($data.Error) { & $add 'Error' 'ERROR' $data.Error 'Actions' }
    elseif ($data.Applied) { & $add 'After' 'OK' 'Spooler restarted' 'State' }
    return $results
}
