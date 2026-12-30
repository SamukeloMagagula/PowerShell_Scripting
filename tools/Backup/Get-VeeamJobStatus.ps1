# Get-VeeamJobStatus.ps1
# Veeam B&R job state via VeeamPSSnapIn / Veeam.Backup.PowerShell.

function Get-VeeamJobStatus {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$TargetInfo)

    $target = $TargetInfo.Target

    $block = {
        if (-not (Get-PSSnapin -Registered -Name VeeamPSSnapIn -ErrorAction SilentlyContinue) -and
            -not (Get-Module -ListAvailable Veeam.Backup.PowerShell)) {
            return [PSCustomObject]@{ Error='Veeam PowerShell module/snap-in not found. Run on the Veeam B&R server.' }
        }
        try {
            if (Get-Module -ListAvailable Veeam.Backup.PowerShell) { Import-Module Veeam.Backup.PowerShell }
            else { Add-PSSnapin VeeamPSSnapIn }
            $jobs = Get-VBRJob | ForEach-Object {
                $last = $_.FindLastSession()
                [PSCustomObject]@{
                    Name = $_.Name; Type = $_.JobType.ToString()
                    LastResult = if ($last) { $last.Result.ToString() } else { 'Never' }
                    LastEnd    = if ($last) { $last.EndTime } else { $null }
                }
            }
            return [PSCustomObject]@{ Error=$null; Jobs=$jobs }
        } catch { return [PSCustomObject]@{ Error=$_.Exception.Message } }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add 'Veeam' 'ERROR' $data.Error 'Collection'; return $results }

    foreach ($j in $data.Jobs) {
        $st = switch ($j.LastResult) { 'Success' { 'OK' } 'Warning' { 'WARN' } 'Failed' { 'FAIL' } default { 'INFO' } }
        & $add $j.Name $st "Type=$($j.Type) Result=$($j.LastResult) EndTime=$($j.LastEnd)" 'Jobs'
    }
    return $results
}
