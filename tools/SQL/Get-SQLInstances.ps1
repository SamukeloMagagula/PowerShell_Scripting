# Get-SQLInstances.ps1
# SQL instances + service state + TCP port.

function Get-SQLInstances {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        $instances = @()
        try {
            $inst = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\Instance Names\SQL' -ErrorAction SilentlyContinue
            if ($inst) {
                foreach ($prop in $inst.PSObject.Properties) {
                    if ($prop.Name -match '^PS') { continue }
                    $instanceId = $prop.Value
                    $svcName = if ($prop.Name -eq 'MSSQLSERVER') { 'MSSQLSERVER' } else { "MSSQL`$$($prop.Name)" }
                    $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
                    $port = $null
                    try {
                        $tcp = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\$instanceId\MSSQLServer\SuperSocketNetLib\Tcp\IPAll" -ErrorAction SilentlyContinue
                        if ($tcp.TcpPort)        { $port = $tcp.TcpPort }
                        elseif ($tcp.TcpDynamicPorts) { $port = $tcp.TcpDynamicPorts + ' (dynamic)' }
                    } catch {}
                    $instances += [PSCustomObject]@{
                        Name = $prop.Name
                        InstanceId = $instanceId
                        Service = $svcName
                        Status = if ($svc) { $svc.Status.ToString() } else { 'Unknown' }
                        Port = $port
                    }
                }
            }
            return [PSCustomObject]@{ Error=$null; Rows=$instances }
        } catch {
            return [PSCustomObject]@{ Error=$_.Exception.Message; Rows=@() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'SQL' 'ERROR' $data.Error 'Collection'; return $results }
    if (@($data.Rows).Count -eq 0) { & $add 'SQL instances' 'INFO' 'No SQL Server instances on this host.' 'Summary'; return $results }

    foreach ($r in $data.Rows) {
        $st = if ($r.Status -eq 'Running') { 'OK' } else { 'FAIL' }
        & $add $r.Name $st "Service=$($r.Service) Status=$($r.Status) Port=$($r.Port)" 'Instances'
    }
    return $results
}
