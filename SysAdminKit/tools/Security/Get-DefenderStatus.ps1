# Get-DefenderStatus.ps1
# Defender deep-dive: engine, signatures, threats, exclusions.

function Get-DefenderStatus {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Command Get-MpComputerStatus -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error='Defender cmdlets not available.' }
        }
        try {
            $s = Get-MpComputerStatus -ErrorAction Stop
            $t = Get-MpThreatDetection -ErrorAction SilentlyContinue | Select-Object -First 20
            $p = Get-MpPreference -ErrorAction SilentlyContinue |
                Select-Object ExclusionPath, ExclusionExtension, ExclusionProcess, DisableRealtimeMonitoring, EnableControlledFolderAccess
            return [PSCustomObject]@{ Error=$null; Status=$s; Threats=$t; Prefs=$p }
        } catch { return [PSCustomObject]@{ Error=$_.Exception.Message } }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'Defender' 'ERROR' $data.Error 'Collection'; return $results }

    $st = if ($data.Status.AntivirusEnabled -and $data.Status.RealTimeProtectionEnabled) { 'OK' } else { 'FAIL' }
    & $add 'AV + RTP' $st "AV=$($data.Status.AntivirusEnabled) RTP=$($data.Status.RealTimeProtectionEnabled)" 'Protection'
    $sigS = if ($data.Status.AntivirusSignatureAge -gt 7) { 'FAIL' } elseif ($data.Status.AntivirusSignatureAge -gt 2) { 'WARN' } else { 'OK' }
    & $add 'Signature age' $sigS "$($data.Status.AntivirusSignatureAge) days" 'Protection'
    & $add 'Engine' 'INFO' $data.Status.AMEngineVersion 'Versions'

    foreach ($ex in $data.Prefs.ExclusionPath)      { & $add 'Path exclusion'      'INFO' $ex 'Exclusions' }
    foreach ($ex in $data.Prefs.ExclusionExtension) { & $add 'Extension exclusion' 'INFO' $ex 'Exclusions' }
    foreach ($ex in $data.Prefs.ExclusionProcess)   { & $add 'Process exclusion'   'INFO' $ex 'Exclusions' }

    foreach ($th in $data.Threats) {
        & $add "Threat: $($th.ThreatName)" 'FAIL' "Time=$($th.InitialDetectionTime) Resource=$($th.Resources)" 'Threats'
    }
    return $results
}
