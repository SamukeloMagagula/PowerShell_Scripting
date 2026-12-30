# Get-ServerAudit.ps1
# Full-stack server health audit. Returns an array of SysAdminResult objects.
# Dot-source after importing SysAdminKit.

function Get-ServerAudit {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$MinFreeDiskGB        = $Defaults.MinFreeDiskGB,
        [int]$MaxUptimeHoursWarn   = $Defaults.MaxUptimeHoursWarn,
        [int]$MinFreeMemoryPercent = $Defaults.MinFreeMemoryPercent
    )

    $target = $TargetInfo.Target

    $block = {
        param($MinFreeDiskGB, $MaxUptimeHoursWarn, $MinFreeMemoryPercent)

        $data = [ordered]@{}
        $data.ComputerName = $env:COMPUTERNAME

        try { $data.OS = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop } catch { $data.OS = $null }
        try { $data.CS = Get-CimInstance Win32_ComputerSystem  -ErrorAction Stop } catch { $data.CS = $null }
        try { $data.BIOS = Get-CimInstance Win32_BIOS          -ErrorAction Stop } catch { $data.BIOS = $null }

        # Memory
        if ($data.OS) {
            $totalMB = [math]::Round($data.OS.TotalVisibleMemorySize / 1024, 0)
            $freeMB  = [math]::Round($data.OS.FreePhysicalMemory      / 1024, 0)
            $freePct = if ($totalMB) { [math]::Round(($freeMB / $totalMB) * 100, 1) } else { 0 }
            $data.MemTotalMB = $totalMB
            $data.MemFreeMB  = $freeMB
            $data.MemFreePct = $freePct
        }

        # Uptime
        if ($data.OS) {
            $data.UptimeHours = [math]::Round(((Get-Date) - $data.OS.LastBootUpTime).TotalHours, 1)
        }

        # Disks (all fixed volumes, not just C:)
        try {
            $data.Volumes = Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' -ErrorAction Stop |
                ForEach-Object {
                    [PSCustomObject]@{
                        Drive   = $_.DeviceID
                        FreeGB  = [math]::Round($_.FreeSpace / 1GB, 2)
                        SizeGB  = [math]::Round($_.Size      / 1GB, 2)
                    }
                }
        } catch { $data.Volumes = @() }

        # Pending reboot
        $rebootReasons = @()
        if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $rebootReasons += 'CBS' }
        if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $rebootReasons += 'WindowsUpdate' }
        if (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations -ErrorAction SilentlyContinue) { $rebootReasons += 'FileRename' }
        $data.RebootReasons = $rebootReasons

        # Server roles (best effort — ServerManager not present on clients)
        try {
            if (Get-Command Get-WindowsFeature -ErrorAction SilentlyContinue) {
                $data.Roles = Get-WindowsFeature | Where-Object { $_.Installed -and $_.FeatureType -eq 'Role' } |
                    Select-Object -ExpandProperty Name
            } else { $data.Roles = $null }
        } catch { $data.Roles = $null }

        # Critical services that commonly appear in tickets
        $svcNames = @('LanmanServer','LanmanWorkstation','DNS','DHCPServer','Spooler','W32Time','WinRM','MSSQLSERVER','IISADMIN','W3SVC','EventLog','Netlogon','NTDS','ADWS','DFS','DFSR','BITS')
        $data.Services = foreach ($n in $svcNames) {
            $s = Get-Service -Name $n -ErrorAction SilentlyContinue
            if ($s) { [PSCustomObject]@{ Name = $s.Name; Status = $s.Status.ToString(); StartType = $s.StartType.ToString() } }
        }

        # Defender
        try {
            if (Get-Command Get-MpComputerStatus -ErrorAction SilentlyContinue) {
                $d = Get-MpComputerStatus -ErrorAction Stop
                $data.Defender = [PSCustomObject]@{
                    AntivirusEnabled       = $d.AntivirusEnabled
                    RealTimeEnabled        = $d.RealTimeProtectionEnabled
                    SignatureAgeDays       = $d.AntivirusSignatureAge
                }
            }
        } catch {}

        # Firewall
        try {
            $data.Firewall = Get-NetFirewallProfile -ErrorAction Stop |
                Select-Object Name, Enabled
        } catch { $data.Firewall = $null }

        # Latest patch
        try {
            $data.LastHotfix = Get-HotFix -ErrorAction Stop | Sort-Object InstalledOn -Descending | Select-Object -First 1
        } catch { $data.LastHotfix = $null }

        # Event errors last 24h (quick triage)
        try {
            $since = (Get-Date).AddHours(-24)
            $data.RecentErrors = @{
                System      = (Get-WinEvent -FilterHashtable @{LogName='System';      Level=1,2; StartTime=$since} -ErrorAction SilentlyContinue).Count
                Application = (Get-WinEvent -FilterHashtable @{LogName='Application'; Level=1,2; StartTime=$since} -ErrorAction SilentlyContinue).Count
            }
        } catch { $data.RecentErrors = $null }

        return [PSCustomObject]$data
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block `
                                  -ArgumentList $MinFreeDiskGB, $MaxUptimeHoursWarn, $MinFreeMemoryPercent

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    # System
    & $add 'Computer Name'  'INFO' $data.ComputerName 'System'
    if ($data.CS)  { & $add 'Manufacturer' 'INFO' $data.CS.Manufacturer       'System' }
    if ($data.CS)  { & $add 'Model'        'INFO' $data.CS.Model              'System' }
    if ($data.BIOS){ & $add 'Serial'       'INFO' $data.BIOS.SerialNumber     'System' }
    if ($data.OS)  { & $add 'OS'           'INFO' $data.OS.Caption            'System' }
    if ($data.OS)  { & $add 'OS Version'   'INFO' $data.OS.Version            'System' }
    if ($data.OS)  { & $add 'Last Boot'    'INFO' $data.OS.LastBootUpTime     'System' }

    if ($null -ne $data.UptimeHours) {
        $us = if ($data.UptimeHours -gt $MaxUptimeHoursWarn) { 'WARN' } else { 'OK' }
        & $add 'Uptime' $us "$($data.UptimeHours) hours" 'System'
    }

    if ($null -ne $data.MemTotalMB) {
        $ms = if ($data.MemFreePct -lt $MinFreeMemoryPercent) { 'WARN' } else { 'OK' }
        & $add 'Memory' $ms "$($data.MemFreeMB) MB free of $($data.MemTotalMB) MB ($($data.MemFreePct)%)" 'System'
    }

    if ($data.RebootReasons.Count -gt 0) {
        & $add 'Pending Reboot' 'WARN' "Reasons: $($data.RebootReasons -join ', ')" 'System'
    } else {
        & $add 'Pending Reboot' 'OK' 'No reboot pending' 'System'
    }

    # Storage
    foreach ($v in $data.Volumes) {
        $vs = if ($v.FreeGB -lt $MinFreeDiskGB) { 'FAIL' } else { 'OK' }
        & $add "Volume $($v.Drive)" $vs "$($v.FreeGB) GB free of $($v.SizeGB) GB" 'Storage'
    }

    # Services
    foreach ($s in $data.Services) {
        $ss = switch ($s.Status) {
            'Running' { 'OK' }
            'Stopped' { if ($s.StartType -eq 'Disabled') { 'INFO' } else { 'FAIL' } }
            default   { 'WARN' }
        }
        & $add "Service: $($s.Name)" $ss "$($s.Status) (StartType: $($s.StartType))" 'Services'
    }

    # Security
    if ($data.Defender) {
        $ds = if ($data.Defender.AntivirusEnabled -and $data.Defender.RealTimeEnabled) { 'OK' } else { 'FAIL' }
        & $add 'Windows Defender' $ds "AV:$($data.Defender.AntivirusEnabled) RTP:$($data.Defender.RealTimeEnabled) SigAge:$($data.Defender.SignatureAgeDays)d" 'Security'
    }
    if ($data.Firewall) {
        $disabled = $data.Firewall | Where-Object { -not $_.Enabled }
        if ($disabled) {
            & $add 'Firewall' 'FAIL' "Disabled profiles: $($disabled.Name -join ', ')" 'Security'
        } else {
            & $add 'Firewall' 'OK' 'All profiles enabled' 'Security'
        }
    }

    # Roles
    if ($data.Roles) {
        & $add 'Installed Roles' 'INFO' ($data.Roles -join ', ') 'Roles'
    }

    # Patching
    if ($data.LastHotfix) {
        $age = (Get-Date) - $data.LastHotfix.InstalledOn
        $ps = if ($age.Days -gt 45) { 'WARN' } else { 'OK' }
        & $add 'Last Hotfix' $ps "$($data.LastHotfix.HotFixID) installed $($data.LastHotfix.InstalledOn.ToString('yyyy-MM-dd')) ($([int]$age.TotalDays)d ago)" 'Patching'
    }

    # Events
    if ($data.RecentErrors) {
        $sysS = if ($data.RecentErrors.System      -gt 20) { 'WARN' } else { 'OK' }
        $appS = if ($data.RecentErrors.Application -gt 20) { 'WARN' } else { 'OK' }
        & $add 'System log errors (24h)'      $sysS "$($data.RecentErrors.System) critical/error events"      'Events'
        & $add 'Application log errors (24h)' $appS "$($data.RecentErrors.Application) critical/error events" 'Events'
    }

    return $results
}
