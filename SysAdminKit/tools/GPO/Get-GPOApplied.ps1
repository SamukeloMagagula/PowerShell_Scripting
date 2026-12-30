# Get-GPOApplied.ps1
# gpresult wrapper: which GPOs applied, which were denied, and why.

function Get-GPOApplied {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [string]$User,
        [ValidateSet('User','Computer','Both')][string]$Scope = 'Both'
    )

    $target = $TargetInfo.Target

    $block = {
        param($User, $Scope)
        $xml = "$env:TEMP\gpr_$([guid]::NewGuid().Guid).xml"
        $args = @('/X', $xml, '/F')
        if ($User)  { $args += @('/USER', $User) }
        if ($Scope -eq 'User')     { $args += '/SCOPE'; $args += 'USER' }
        if ($Scope -eq 'Computer') { $args += '/SCOPE'; $args += 'COMPUTER' }
        $out = & gpresult.exe @args 2>&1
        if (-not (Test-Path $xml)) { return [PSCustomObject]@{ Error = "gpresult failed: $out"; Applied=@(); Denied=@() } }
        [xml]$doc = Get-Content $xml
        Remove-Item $xml -Force -ErrorAction SilentlyContinue

        $applied = @()
        $denied  = @()
        foreach ($scope in @('UserResults','ComputerResults')) {
            $node = $doc.Rsop.$scope
            if ($node) {
                $applied += $node.GPO | Where-Object { $_.FilterAllowed -eq 'true' -or $_.FilterAllowed -eq $null -and $_.AccessDenied -ne 'true' } |
                    Select-Object @{N='Scope';E={$scope}}, Name, @{N='Order';E={$_.Link.LinkOrder}}, @{N='Enabled';E={$_.Enabled}}
                $denied += $node.GPO | Where-Object { $_.FilterAllowed -eq 'false' -or $_.AccessDenied -eq 'true' -or $_.Enabled -eq 'false' } |
                    Select-Object @{N='Scope';E={$scope}}, Name, @{N='Reason';E={
                        if ($_.AccessDenied -eq 'true') { 'Access denied' }
                        elseif ($_.FilterAllowed -eq 'false') { "Filter denied: $($_.Filter.SecurityFilter.SID.Name)" }
                        elseif ($_.Enabled -eq 'false') { 'Disabled' }
                        else { 'Unknown' }
                    }}
            }
        }
        return [PSCustomObject]@{ Error=$null; Applied=$applied; Denied=$denied }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $User, $Scope

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'gpresult' 'ERROR' $data.Error 'Collection'; return $results }

    & $add 'Applied GPOs' 'INFO' "$(@($data.Applied).Count) GPOs applied" 'Summary'
    foreach ($g in $data.Applied) { & $add $g.Name 'OK' "Scope=$($g.Scope) Order=$($g.Order) Enabled=$($g.Enabled)" 'Applied' }

    & $add 'Denied / filtered' 'INFO' "$(@($data.Denied).Count) GPOs not applied" 'Summary'
    foreach ($g in $data.Denied) { & $add $g.Name 'WARN' "Scope=$($g.Scope) Reason=$($g.Reason)" 'Denied' }

    return $results
}
