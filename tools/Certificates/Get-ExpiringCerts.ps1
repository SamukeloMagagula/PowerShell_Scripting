# Get-ExpiringCerts.ps1
# Certs in LocalMachine\My + WebHosting + Root (optional). Red/amber on days-to-expiry.

function Get-ExpiringCerts {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$WarnDays = 60,
        [int]$FailDays = 14,
        [string[]]$Stores = @('My','WebHosting')
    )

    $target = $TargetInfo.Target

    $block = {
        param($Stores)
        $rows = foreach ($store in $Stores) {
            $path = "Cert:\LocalMachine\$store"
            if (Test-Path $path) {
                Get-ChildItem $path -ErrorAction SilentlyContinue | ForEach-Object {
                    [PSCustomObject]@{
                        Store     = $store
                        Subject   = $_.Subject
                        Issuer    = $_.Issuer
                        NotAfter  = $_.NotAfter
                        DaysLeft  = [int]($_.NotAfter - (Get-Date)).TotalDays
                        Thumbprint= $_.Thumbprint
                        HasPrivateKey = $_.HasPrivateKey
                    }
                }
            }
        }
        return $rows | Sort-Object DaysLeft
    }

    $rows = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Stores

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    foreach ($r in $rows) {
        $st = if ($r.DaysLeft -lt 0) { 'FAIL' }
              elseif ($r.DaysLeft -lt $FailDays) { 'FAIL' }
              elseif ($r.DaysLeft -lt $WarnDays) { 'WARN' }
              else { 'OK' }
        & $add $r.Subject $st "Expires $($r.NotAfter) ($($r.DaysLeft)d) Issuer=$($r.Issuer) Store=$($r.Store) Thumb=$($r.Thumbprint)" 'Certificates'
    }
    return $results
}
