# Get-StoragePoolHealth.ps1
# Storage Spaces / S2D pool health, virtual disk status.

function Get-StoragePoolHealth {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-Command Get-StoragePool -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error = 'Storage module not present.'; Pools = @(); Vds = @() }
        }
        try {
            $pools = Get-StoragePool -IsPrimordial $false -ErrorAction Stop |
                Select-Object FriendlyName, HealthStatus, OperationalStatus,
                              @{N='SizeGB';E={[math]::Round($_.Size/1GB,1)}},
                              @{N='UsedGB';E={[math]::Round(($_.Size - $_.AllocatedSize)/1GB,1)}}
            $vds = Get-VirtualDisk -ErrorAction SilentlyContinue |
                Select-Object FriendlyName, HealthStatus, OperationalStatus, ResiliencySettingName,
                              @{N='SizeGB';E={[math]::Round($_.Size/1GB,1)}}
            return [PSCustomObject]@{ Error = $null; Pools = $pools; Vds = $vds }
        } catch {
            return [PSCustomObject]@{ Error = $_.Exception.Message; Pools = @(); Vds = @() }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'Storage pools' 'ERROR' $data.Error 'Collection'; return $results }

    if (@($data.Pools).Count -eq 0) { & $add 'Storage pools' 'INFO' 'No non-primordial pools' 'Summary' }

    foreach ($p in $data.Pools) {
        $st = switch ($p.HealthStatus) { 'Healthy' { 'OK' } 'Warning' { 'WARN' } default { 'FAIL' } }
        & $add "Pool: $($p.FriendlyName)" $st "$($p.OperationalStatus) Size=$($p.SizeGB)GB Alloc=$($p.UsedGB)GB" 'Pools'
    }
    foreach ($v in $data.Vds) {
        $st = switch ($v.HealthStatus) { 'Healthy' { 'OK' } 'Warning' { 'WARN' } default { 'FAIL' } }
        & $add "VD: $($v.FriendlyName)" $st "$($v.OperationalStatus) $($v.ResiliencySettingName) $($v.SizeGB)GB" 'Virtual Disks'
    }
    return $results
}
