# Get-ISCSISessions.ps1
# iSCSI initiator targets + sessions.

function Get-ISCSISessions {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Command Get-IscsiTarget -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error = 'iSCSI module not present.'; Targets = @(); Sessions = @() }
        }
        try {
            $t = Get-IscsiTarget -ErrorAction Stop | Select-Object NodeAddress, IsConnected
            $s = Get-IscsiSession -ErrorAction SilentlyContinue | Select-Object TargetNodeAddress, IsConnected, IsPersistent, InitiatorPortalAddress
            return [PSCustomObject]@{ Error = $null; Targets = $t; Sessions = $s }
        } catch {
            return [PSCustomObject]@{ Error = $_.Exception.Message; Targets = @(); Sessions = @() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'iSCSI' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($t in $data.Targets) {
        $st = if ($t.IsConnected) { 'OK' } else { 'WARN' }
        & $add "Target: $($t.NodeAddress)" $st "Connected=$($t.IsConnected)" 'Targets'
    }
    foreach ($s in $data.Sessions) {
        & $add "Session: $($s.TargetNodeAddress)" 'INFO' "From=$($s.InitiatorPortalAddress) Persistent=$($s.IsPersistent)" 'Sessions'
    }
    return $results
}
