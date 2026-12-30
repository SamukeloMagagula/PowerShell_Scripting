# Get-WUAHealth.ps1
# Windows Update agent state: service, last check, last install, WSUS/SCCM config.

function Get-WUAHealth {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        $out = [ordered]@{}
        $out.Service    = Get-Service wuauserv -ErrorAction SilentlyContinue
        $out.UsoService = Get-Service UsoSvc    -ErrorAction SilentlyContinue
        try {
            $au = New-Object -ComObject Microsoft.Update.AutoUpdate
            $out.Results = $au.Results
        } catch {}
        try {
            $wu = Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' -ErrorAction SilentlyContinue
            $au = Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' -ErrorAction SilentlyContinue
            $out.WSUSServer = $wu.WUServer
            $out.UseWSUS    = $au.UseWUServer
        } catch {}
        return [PSCustomObject]$out
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    foreach ($svcPair in @(@{ N='wuauserv'; S=$data.Service }, @{ N='UsoSvc'; S=$data.UsoService })) {
        if ($svcPair.S) {
            $st = if ($svcPair.S.Status -eq 'Running') { 'OK' } elseif ($svcPair.S.StartType -eq 'Disabled') { 'FAIL' } else { 'WARN' }
            & $add $svcPair.N $st "$($svcPair.S.Status) ($($svcPair.S.StartType))" 'Services'
        }
    }
    if ($data.Results) {
        & $add 'Last search'  'INFO' $data.Results.LastSearchSuccessDate         'Last Runs'
        & $add 'Last install' 'INFO' $data.Results.LastInstallationSuccessDate   'Last Runs'
    }
    if ($data.WSUSServer) {
        & $add 'WSUS server' 'INFO' "$($data.WSUSServer) (UseWUServer=$($data.UseWSUS))" 'Config'
    } else {
        & $add 'WSUS server' 'INFO' 'Using Microsoft Update (no WSUS configured)' 'Config'
    }
    return $results
}
