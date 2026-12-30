# Test-RDPReach.ps1
# From a vantage point: 3389 open? NLA negotiates? Optional -User in Remote Desktop Users group check on dest.

function Test-RDPReach {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Destination,
        [string]$User
    )

    $target = $TargetInfo.Target

    $block = {
        param($Destination, $User)
        $out = [ordered]@{ Destination=$Destination }
        $tcp = New-Object System.Net.Sockets.TcpClient
        try {
            $iar = $tcp.BeginConnect($Destination, 3389, $null, $null)
            $out.TCP = $iar.AsyncWaitHandle.WaitOne(2500, $false) -and (& { $tcp.EndConnect($iar); $tcp.Connected })
        } catch { $out.TCP = $false } finally { try { $tcp.Close() } catch {} }

        # Query group membership on destination
        if ($out.TCP -and $User) {
            try {
                $members = Invoke-Command -ComputerName $Destination -ScriptBlock {
                    param($U)
                    try { (Get-LocalGroupMember -Group 'Remote Desktop Users' -ErrorAction Stop).Name }
                    catch { @() }
                } -ArgumentList $User -ErrorAction Stop
                $out.InGroup = ($members -contains $User) -or ($members -match "\\$User$")
            } catch { $out.InGroup = $null; $out.GroupError = $_.Exception.Message }
        }
        return [PSCustomObject]$out
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Destination, $User

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    & $add "TCP 3389 to $Destination" $(if ($data.TCP) { 'OK' } else { 'FAIL' }) $(if ($data.TCP) { 'Port open' } else { 'Closed or filtered' }) 'Reachability'
    if ($User) {
        if ($null -ne $data.InGroup) {
            & $add "$User in RD Users" $(if ($data.InGroup) { 'OK' } else { 'FAIL' }) 'Membership check' 'Authorization'
        } else {
            & $add "Group check" 'ERROR' $data.GroupError 'Authorization'
        }
    }
    return $results
}
