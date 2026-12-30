# Compare-GPOApplied.ps1
# Compare the GPO application list between two users/machines.
# Useful for "Why does this work for colleague X but not me?"

function Compare-GPOApplied {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$UserA,
        [Parameter(Mandatory)][string]$UserB
    )

    $target = $TargetInfo.Target

    $block = {
        param($User)
        $xml = "$env:TEMP\gpr_$([guid]::NewGuid().Guid).xml"
        $out = & gpresult.exe /X $xml /F /USER $User 2>&1
        if (-not (Test-Path $xml)) { return @{ Error = "$out"; GPOs = @() } }
        [xml]$doc = Get-Content $xml
        Remove-Item $xml -Force -ErrorAction SilentlyContinue
        $gpos = @()
        foreach ($scope in @('UserResults','ComputerResults')) {
            $node = $doc.Rsop.$scope
            if ($node) { $gpos += $node.GPO | Select-Object -ExpandProperty Name }
        }
        return @{ Error = $null; GPOs = $gpos | Sort-Object -Unique }
    }

    $a = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $UserA
    $b = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $UserB

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($a.Error) { & $add "$UserA gpresult" 'ERROR' $a.Error 'Collection' }
    if ($b.Error) { & $add "$UserB gpresult" 'ERROR' $b.Error 'Collection' }
    if ($a.Error -or $b.Error) { return $results }

    $onlyA = @($a.GPOs | Where-Object { $_ -notin $b.GPOs })
    $onlyB = @($b.GPOs | Where-Object { $_ -notin $a.GPOs })
    $both  = @($a.GPOs | Where-Object { $_ -in $b.GPOs })

    & $add 'Common GPOs' 'INFO' "$($both.Count) applied to both users" 'Summary'
    foreach ($g in $both)  { & $add $g 'OK'   'Applied to both users' 'Common' }
    foreach ($g in $onlyA) { & $add $g 'WARN' "Only $UserA gets this" "Only $UserA" }
    foreach ($g in $onlyB) { & $add $g 'WARN' "Only $UserB gets this" "Only $UserB" }

    return $results
}
