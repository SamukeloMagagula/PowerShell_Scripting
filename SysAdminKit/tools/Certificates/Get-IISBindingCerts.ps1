# Get-IISBindingCerts.ps1
# Map each HTTPS IIS binding to its cert and flag expiring/expired ones.

function Get-IISBindingCerts {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$WarnDays = 60,
        [int]$FailDays = 14
    )

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Module -ListAvailable WebAdministration)) {
            return [PSCustomObject]@{ Error = 'WebAdministration module not available. Install IIS Management Scripts.'; Rows = @() }
        }
        Import-Module WebAdministration -ErrorAction SilentlyContinue
        try {
            $rows = foreach ($site in Get-Website) {
                foreach ($b in $site.bindings.Collection) {
                    if ($b.protocol -ne 'https') { continue }
                    $thumb = $b.certificateHash
                    $cert  = if ($thumb) { Get-ChildItem Cert:\LocalMachine\My -ErrorAction SilentlyContinue | Where-Object Thumbprint -eq $thumb | Select-Object -First 1 } else { $null }
                    [PSCustomObject]@{
                        Site      = $site.Name
                        Binding   = $b.bindingInformation
                        Thumbprint= $thumb
                        Subject   = $cert.Subject
                        NotAfter  = $cert.NotAfter
                        DaysLeft  = if ($cert) { [int]($cert.NotAfter - (Get-Date)).TotalDays } else { $null }
                    }
                }
            }
            return [PSCustomObject]@{ Error=$null; Rows=$rows }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'IIS binding certs' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($r in $data.Rows) {
        if (-not $r.Thumbprint) {
            & $add "$($r.Site) ($($r.Binding))" 'FAIL' 'HTTPS binding with no certificate hash' 'Bindings'; continue
        }
        if (-not $r.Subject)    {
            & $add "$($r.Site) ($($r.Binding))" 'FAIL' "Cert $($r.Thumbprint) not found in LocalMachine\My" 'Bindings'; continue
        }
        $st = if ($r.DaysLeft -lt $FailDays) { 'FAIL' } elseif ($r.DaysLeft -lt $WarnDays) { 'WARN' } else { 'OK' }
        & $add "$($r.Site) ($($r.Binding))" $st "Subject=$($r.Subject) Expires=$($r.NotAfter) ($($r.DaysLeft)d)" 'Bindings'
    }
    return $results
}
