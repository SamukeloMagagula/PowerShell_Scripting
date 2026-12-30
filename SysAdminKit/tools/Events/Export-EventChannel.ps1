# Export-EventChannel.ps1
# Export an event log channel to .evtx under the reports folder for offline analysis.

function Export-EventChannel {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Channel
    )

    $target = $TargetInfo.Target
    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    $out = Join-Path $Defaults.ReportRoot ("{0}_{1}_{2}.evtx" -f ($target -replace '[^A-Za-z0-9.-]','_'), ($Channel -replace '[/\\]','_'), (Get-Date -Format yyyyMMdd_HHmmss))

    $block = {
        param($Channel, $Out)
        try {
            # wevtutil epl exports channel to an .evtx file
            $null = & wevtutil epl $Channel $Out 2>&1
            if (-not (Test-Path $Out)) { return @{ Error = "wevtutil did not produce $Out" } }
            return @{ Error = $null; Path = $Out; Size = (Get-Item $Out).Length }
        } catch { return @{ Error = $_.Exception.Message } }
    }

    # Must run on target. If remote, path is on the target — copy back.
    if ($TargetInfo.IsLocal) {
        $r = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Channel, $out
        if ($r.Error) { & $add 'Export' 'ERROR' $r.Error 'Collection'; return $results }
        & $add 'Export' 'OK' "Saved to $($r.Path) ($([math]::Round($r.Size/1KB,1)) KB)" 'Export'
    } else {
        # Export on target to its own TEMP, then copy via admin share
        $remoteTmp = "C:\Windows\Temp\sak_$(Get-Random).evtx"
        $r = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Channel, $remoteTmp
        if ($r.Error) { & $add 'Export' 'ERROR' $r.Error 'Collection'; return $results }
        try {
            $share = "\\$($TargetInfo.Target)\C`$\Windows\Temp\$(Split-Path $remoteTmp -Leaf)"
            Copy-Item $share -Destination $out -Force -ErrorAction Stop
            & $add 'Export' 'OK' "Copied from $($TargetInfo.Target) to $out" 'Export'
        } catch {
            & $add 'Export' 'ERROR' "Export OK on target ($remoteTmp) but copy-back failed: $($_.Exception.Message)" 'Collection'
        }
    }
    return $results
}
