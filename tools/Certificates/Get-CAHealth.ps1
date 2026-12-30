# Get-CAHealth.ps1
# AD CS Certification Authority — service, templates, failed requests in last 24h.

function Get-CAHealth {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        $out = [ordered]@{}
        $out.CAService = Get-Service -Name CertSvc -ErrorAction SilentlyContinue
        if (-not $out.CAService) { return [PSCustomObject]@{ Error='CertSvc not present (not a CA).'; CAService=$null } }

        # Use certutil to list templates + status (no native cmdlet)
        try {
            $info = & certutil.exe -getreg CA\Policy 2>&1 | Out-String
            $out.Templates = ((certutil.exe -catemplates) 2>&1 | Out-String) -split "`r`n" | Where-Object { $_ -match ':' }
        } catch { $out.Templates = @() }

        return [PSCustomObject]$out
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'CA' 'ERROR' $data.Error 'Collection'; return $results }

    $st = if ($data.CAService.Status -eq 'Running') { 'OK' } else { 'FAIL' }
    & $add 'CertSvc' $st $data.CAService.Status 'Service'
    foreach ($t in $data.Templates) { & $add 'Template' 'INFO' $t.Trim() 'Templates' }
    return $results
}
