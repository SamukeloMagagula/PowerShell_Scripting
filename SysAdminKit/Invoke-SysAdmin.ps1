<#
.SYNOPSIS
    SysAdminKit dispatcher - one entry point for ticket-driven Windows server diagnostics.
.DESCRIPTION
    Runs a named diagnostic Action against a Target (local or remote via PS Remoting),
    writes a tagged HTML + JSON report into Documents\SysAdminKit\Reports, and opens
    the report in the default browser (unless -NoBrowser).

    Mutating actions (Repair-*) require -Apply; they report a dry-run plan otherwise.

.EXAMPLE
    .\Invoke-SysAdmin.ps1 -Action ServerAudit -Target DC01 -Ticket INC12345

.EXAMPLE
    .\Invoke-SysAdmin.ps1 -Action UserTrouble -User jdoe -Ticket INC12346

.EXAMPLE
    .\Invoke-SysAdmin.ps1 -Action ServiceRepair -Target PRT01 -Name Spooler -Apply -Ticket INC99999
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet(
        # Audit / inventory / drift
        'ServerAudit','InventoryReport','BaselineDrift',
        # Events
        'EventSummary','EventsByTime','ExportEventChannel',
        # Active Directory
        'UserTrouble','GroupMembers','DCHealth','ReplicationStatus','FSMORoles','ADTrust','RepairADUser',
        # Security
        'LogonFailures','LocalAdmins','DefenderStatus','AuditPolicy',
        # Networking
        'NetworkConfig','PortTest','FirewallRules','TlsTest','TraceRoute',
        # File services
        'ShareAccess','OpenFiles','DFSNHealth','DFSRBacklog','FSRMQuotas',
        # Services
        'ServiceDeps','ServiceCrashes','ServiceRepair',
        # DNS
        'DNSResolution','DNSZoneHealth','StaleDNSRecords','DNSForwarders',
        # DHCP
        'DHCPScopeHealth','DHCPLeases','DHCPFailover',
        # GPO
        'GPOApplied','GPOReport','GPOCompare',
        # Storage
        'DiskHealth','VolumeUsage','StoragePoolHealth','ISCSISessions',
        # Certificates
        'ExpiringCerts','IISBindingCerts','CAHealth',
        # IIS
        'IISState','IISRepairPool','IISLogs',
        # SQL
        'SQLInstances','SQLConnect','SQLJobFailures','SQLDatabaseState',
        # Updates
        'PendingUpdates','WUAHealth','SCCMClientState',
        # Performance
        'TopProcesses','PerfSnapshot','DiskIO',
        # Print
        'PrintQueueState','PrinterDrivers','RepairSpooler',
        # Scheduled Tasks
        'TaskFailures','TaskHistory',
        # Remote Access
        'RDPReach','RDSSessionHosts','RDLicenseState',
        # Backup
        'WSBStatus','VeeamJobStatus','AzureBackupStatus','BackupAge',
        # Hyper-V
        'VMInventory','VMReplicaHealth','VMCheckpoints','RepairVM',
        # Cluster
        'ClusterHealth','ClusterEvents','ClusterNetworks'
    )]
    [string]$Action,

    [string]$Target = $env:COMPUTERNAME,
    [string]$Destination,
    [int[]]$Ports,
    [int]$Port,
    [ValidateSet('Inbound','Outbound','Any')][string]$Direction = 'Any',
    [string]$User,
    [string]$UserB,
    [string]$Group,
    [switch]$Recursive,
    [string]$Ticket,
    [int]$Hours = 24,
    [int]$Days,
    [int]$MaxHops = 20,
    [string]$Share,
    [string]$Namespace,
    [string]$ClientComputer,
    [string]$PathLike,
    [int]$WarnPct = 80,
    [int]$FailPct = 95,
    [int]$WarnDays = 60,
    [int]$FailDays = 14,
    [int]$WarnThreshold = 100,
    [int]$FailThreshold = 1000,
    [int]$WarnHours = 24,
    [int]$FailHours = 48,
    [string]$Name,
    [ValidateSet('Restart','Start','Stop','Recycle','Shutdown','TurnOff','Save','Unlock','Enable','Disable','ForcePwdChange')][string]$Operation,
    [ValidateSet('Automatic','AutomaticDelayed','Manual','Disabled')][string]$StartType,
    [switch]$Apply,
    [switch]$IncludeStateChanges,
    [string]$DomainController,
    [string]$Zone,
    [string]$ScopeId,
    [string]$HostLike,
    [string]$MacLike,
    [string]$GpoName,
    [string]$Site,
    [string]$Filter,
    [int]$Lines,
    [string]$Server,
    [string]$Database = 'master',
    [string]$BaselinePath,
    [string]$Channel,
    [string]$TaskName,
    [datetime]$From,
    [datetime]$To,
    [datetime]$LastBackup,
    [string[]]$Logs,
    [string[]]$DnsServer,
    [string]$TestDomain = 'microsoft.com',
    [int]$TopN = 10,
    [int]$Samples = 3,
    [int]$Interval = 2,
    [int]$Limit,
    [ValidateSet('User','Computer','Both')][string]$Scope = 'Both',
    [switch]$NoBrowser
)

$ErrorActionPreference = 'Stop'
$startTime = Get-Date

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Import-Module (Join-Path $here 'SysAdminKit.psd1') -Force -ErrorAction Stop

# Action -> relative tool script
$toolFile = switch ($Action) {
    'ServerAudit'        { 'Audit\Get-ServerAudit.ps1' }
    'InventoryReport'    { 'Audit\Get-InventoryReport.ps1' }
    'BaselineDrift'      { 'Audit\Get-BaselineDrift.ps1' }

    'EventSummary'       { 'Events\Get-EventSummary.ps1' }
    'EventsByTime'       { 'Events\Get-EventsByTime.ps1' }
    'ExportEventChannel' { 'Events\Export-EventChannel.ps1' }

    'UserTrouble'        { 'ActiveDirectory\Get-UserTroubles.ps1' }
    'GroupMembers'       { 'ActiveDirectory\Get-GroupMembers.ps1' }
    'DCHealth'           { 'ActiveDirectory\Get-DCHealth.ps1' }
    'ReplicationStatus'  { 'ActiveDirectory\Get-ReplicationStatus.ps1' }
    'FSMORoles'          { 'ActiveDirectory\Get-FSMORoles.ps1' }
    'ADTrust'            { 'ActiveDirectory\Get-ADTrust.ps1' }
    'RepairADUser'       { 'ActiveDirectory\Repair-ADUser.ps1' }

    'LogonFailures'      { 'Security\Get-LogonFailures.ps1' }
    'LocalAdmins'        { 'Security\Get-LocalAdmins.ps1' }
    'DefenderStatus'     { 'Security\Get-DefenderStatus.ps1' }
    'AuditPolicy'        { 'Security\Get-AuditPolicy.ps1' }

    'NetworkConfig'      { 'Networking\Get-NetworkConfig.ps1' }
    'PortTest'           { 'Networking\Test-Port.ps1' }
    'FirewallRules'      { 'Networking\Get-FirewallRules.ps1' }
    'TlsTest'            { 'Networking\Test-TLSHandshake.ps1' }
    'TraceRoute'         { 'Networking\Get-TraceRoute.ps1' }

    'ShareAccess'        { 'FileServices\Get-ShareAccess.ps1' }
    'OpenFiles'          { 'FileServices\Get-OpenFiles.ps1' }
    'DFSNHealth'         { 'FileServices\Get-DFSNHealth.ps1' }
    'DFSRBacklog'        { 'FileServices\Get-DFSRBacklog.ps1' }
    'FSRMQuotas'         { 'FileServices\Get-FSRMQuotaUsage.ps1' }

    'ServiceDeps'        { 'Services\Get-ServiceDeps.ps1' }
    'ServiceCrashes'     { 'Services\Get-ServiceCrashes.ps1' }
    'ServiceRepair'      { 'Services\Repair-Service.ps1' }

    'DNSResolution'      { 'DNS\Test-DNSResolution.ps1' }
    'DNSZoneHealth'      { 'DNS\Get-DNSZoneHealth.ps1' }
    'StaleDNSRecords'    { 'DNS\Get-StaleDNSRecords.ps1' }
    'DNSForwarders'      { 'DNS\Test-DNSForwarders.ps1' }

    'DHCPScopeHealth'    { 'DHCP\Get-DHCPScopeHealth.ps1' }
    'DHCPLeases'         { 'DHCP\Get-DHCPLeases.ps1' }
    'DHCPFailover'       { 'DHCP\Test-DHCPFailover.ps1' }

    'GPOApplied'         { 'GPO\Get-GPOApplied.ps1' }
    'GPOReport'          { 'GPO\Get-GPOReport.ps1' }
    'GPOCompare'         { 'GPO\Compare-GPOApplied.ps1' }

    'DiskHealth'         { 'Storage\Get-DiskHealth.ps1' }
    'VolumeUsage'        { 'Storage\Get-VolumeUsage.ps1' }
    'StoragePoolHealth'  { 'Storage\Get-StoragePoolHealth.ps1' }
    'ISCSISessions'      { 'Storage\Get-ISCSISessions.ps1' }

    'ExpiringCerts'      { 'Certificates\Get-ExpiringCerts.ps1' }
    'IISBindingCerts'    { 'Certificates\Get-IISBindingCerts.ps1' }
    'CAHealth'           { 'Certificates\Get-CAHealth.ps1' }

    'IISState'           { 'IIS\Get-IISState.ps1' }
    'IISRepairPool'      { 'IIS\Repair-AppPool.ps1' }
    'IISLogs'            { 'IIS\Get-IISLogs.ps1' }

    'SQLInstances'       { 'SQL\Get-SQLInstances.ps1' }
    'SQLConnect'         { 'SQL\Test-SQLConnectivity.ps1' }
    'SQLJobFailures'     { 'SQL\Get-SQLJobFailures.ps1' }
    'SQLDatabaseState'   { 'SQL\Get-SQLDatabaseState.ps1' }

    'PendingUpdates'     { 'Updates\Get-PendingUpdates.ps1' }
    'WUAHealth'          { 'Updates\Get-WUAHealth.ps1' }
    'SCCMClientState'    { 'Updates\Get-SCCMClientState.ps1' }

    'TopProcesses'       { 'Performance\Get-TopProcesses.ps1' }
    'PerfSnapshot'       { 'Performance\Get-PerfSnapshot.ps1' }
    'DiskIO'             { 'Performance\Get-DiskIO.ps1' }

    'PrintQueueState'    { 'PrintServices\Get-PrintQueueState.ps1' }
    'PrinterDrivers'     { 'PrintServices\Get-PrinterDrivers.ps1' }
    'RepairSpooler'      { 'PrintServices\Repair-Spooler.ps1' }

    'TaskFailures'       { 'ScheduledTasks\Get-TaskFailures.ps1' }
    'TaskHistory'        { 'ScheduledTasks\Get-TaskHistory.ps1' }

    'RDPReach'           { 'RemoteAccess\Test-RDPReach.ps1' }
    'RDSSessionHosts'    { 'RemoteAccess\Get-RDSSessionHosts.ps1' }
    'RDLicenseState'     { 'RemoteAccess\Get-RDLicenseState.ps1' }

    'WSBStatus'          { 'Backup\Get-WSBStatus.ps1' }
    'VeeamJobStatus'     { 'Backup\Get-VeeamJobStatus.ps1' }
    'AzureBackupStatus'  { 'Backup\Get-AzureBackupStatus.ps1' }
    'BackupAge'          { 'Backup\Test-BackupAge.ps1' }

    'VMInventory'        { 'HyperV\Get-VMInventory.ps1' }
    'VMReplicaHealth'    { 'HyperV\Get-VMReplicaHealth.ps1' }
    'VMCheckpoints'      { 'HyperV\Get-VMCheckpoints.ps1' }
    'RepairVM'           { 'HyperV\Repair-VM.ps1' }

    'ClusterHealth'      { 'Cluster\Get-ClusterHealth.ps1' }
    'ClusterEvents'      { 'Cluster\Get-ClusterEvents.ps1' }
    'ClusterNetworks'    { 'Cluster\Test-ClusterNetworks.ps1' }
}
. (Join-Path $here "tools\$toolFile")

Write-SysAdminLog "SysAdminKit starting: Action=$Action Target=$Target Ticket=$Ticket"
if (-not (Test-SysAdminElevated)) { Write-SysAdminLog 'Not running as Administrator. Some checks may be limited.' -Level WARN }

# Mutating actions list - required to pass -Apply
$mutating = @('ServiceRepair','RepairADUser','IISRepairPool','RepairSpooler','RepairVM')
if ($Action -in $mutating -and -not $Apply) {
    Write-SysAdminLog 'DRY-RUN: no changes will be made. Pass -Apply to actually mutate state.' -Level WARN
}

# Per-action parameter validation
switch ($Action) {
    'UserTrouble'    { if (-not $User)        { throw "'UserTrouble' requires -User" } }
    'GroupMembers'   { if (-not $Group)       { throw "'GroupMembers' requires -Group" } }
    'RepairADUser'   { if (-not $User)        { throw "'RepairADUser' requires -User" }
                       if (-not $Operation)   { $Operation = 'Unlock' } }
    'PortTest'       { if (-not $Destination) { throw "'PortTest' requires -Destination" }
                       if (-not $Ports)       { throw "'PortTest' requires -Ports" } }
    'TlsTest'        { if (-not $Destination) { throw "'TlsTest' requires -Destination" }
                       if (-not $Port)        { $Port = 443 } }
    'TraceRoute'     { if (-not $Destination) { throw "'TraceRoute' requires -Destination" } }
    'ShareAccess'    { if (-not $Share)       { throw "'ShareAccess' requires -Share" } }
    'DFSNHealth'     { if (-not $Namespace)   { throw "'DFSNHealth' requires -Namespace" } }
    'ServiceDeps'    { if (-not $Name)        { throw "'ServiceDeps' requires -Name" } }
    'ServiceRepair'  { if (-not $Name)        { throw "'ServiceRepair' requires -Name" }
                       if (-not $Operation)   { $Operation = 'Restart' } }
    'DNSResolution'  { if (-not $Name)        { throw "'DNSResolution' requires -Name" } }
    'StaleDNSRecords'{ if (-not $Zone)        { throw "'StaleDNSRecords' requires -Zone" }
                       if (-not $Days)        { $Days = 30 } }
    'GPOReport'      { if (-not $GpoName)     { throw "'GPOReport' requires -GpoName" } }
    'GPOCompare'     { if (-not $User)        { throw "'GPOCompare' requires -User (A) and -UserB (B)" }
                       if (-not $UserB)       { throw "'GPOCompare' requires -UserB" } }
    'IISRepairPool'  { if (-not $Name)        { throw "'IISRepairPool' requires -Name" }
                       if (-not $Operation)   { $Operation = 'Recycle' } }
    'IISLogs'        { if (-not $Site)        { throw "'IISLogs' requires -Site" }
                       if (-not $Lines)       { $Lines = 50 } }
    'SQLConnect'     { if (-not $Server)      { throw "'SQLConnect' requires -Server" } }
    'SQLJobFailures' { if (-not $Server)      { throw "'SQLJobFailures' requires -Server" }
                       if (-not $Days)        { $Days = 7 } }
    'SQLDatabaseState' { if (-not $Server)    { throw "'SQLDatabaseState' requires -Server" } }
    'RepairVM'       { if (-not $Name)        { throw "'RepairVM' requires -Name" }
                       if (-not $Operation)   { $Operation = 'Start' } }
    'RDPReach'       { if (-not $Destination) { throw "'RDPReach' requires -Destination" } }
    'TaskHistory'    { if (-not $TaskName)    { throw "'TaskHistory' requires -TaskName" } }
    'EventsByTime'   { if (-not $From)        { throw "'EventsByTime' requires -From (datetime)" }
                       if (-not $To)          { $To = Get-Date } }
    'ExportEventChannel' { if (-not $Channel) { throw "'ExportEventChannel' requires -Channel (e.g. Microsoft-Windows-DNS-Client/Operational)" } }
    'BaselineDrift'  { if (-not $BaselinePath){ throw "'BaselineDrift' requires -BaselinePath (prior ServerAudit JSON)" } }
}

# Actions that don't need target reachability (AD-side or client-side)
$noProbe = @('UserTrouble','GroupMembers','FSMORoles','ADTrust','RepairADUser','BackupAge')

$results = $null
try {
    if ($Action -in $noProbe) {
        $results = switch ($Action) {
            'UserTrouble'  { Get-UserTroubles  -User $User -DomainController $DomainController }
            'GroupMembers' { Get-GroupMembers  -Group $Group -Recursive:$Recursive }
            'FSMORoles'    { Get-FSMORoles }
            'ADTrust'      { Get-ADTrust }
            'RepairADUser' { Repair-ADUser     -User $User -Operation $Operation -Apply:$Apply }
            'BackupAge'    {
                $t = Test-SysAdminTarget -Target $Target
                $args = @{ TargetInfo = $t }
                if ($LastBackup) { $args.LastBackup = $LastBackup }
                if ($WarnHours)  { $args.WarnHours  = $WarnHours }
                if ($FailHours)  { $args.FailHours  = $FailHours }
                Test-BackupAge @args
            }
        }
        if ($Action -ne 'BackupAge') { $Target = 'ActiveDirectory' }
    } else {
        Write-SysAdminLog "Probing $Target ..."
        $t = Test-SysAdminTarget -Target $Target
        if (-not $t.Reachable) { throw "Target $Target did not respond to ICMP." }
        if (-not $t.IsLocal -and -not $t.WinRm) { throw "Target $Target reachable but WinRM is off. On the server: Enable-PSRemoting -Force" }
        Write-SysAdminLog ("Target OK: ICMP={0} WinRM={1}" -f $t.Reachable, $t.WinRm)

        $results = switch ($Action) {
            'ServerAudit'       { Get-ServerAudit    -TargetInfo $t }
            'InventoryReport'   { Get-InventoryReport -TargetInfo $t }
            'BaselineDrift'     { Get-BaselineDrift  -TargetInfo $t -BaselinePath $BaselinePath }

            'EventSummary'      { Get-EventSummary   -TargetInfo $t -Hours $Hours }
            'EventsByTime'      { $a = @{ TargetInfo=$t; From=$From; To=$To }; if ($Logs){ $a.Logs=$Logs }; Get-EventsByTime @a }
            'ExportEventChannel'{ Export-EventChannel -TargetInfo $t -Channel $Channel }

            'DCHealth'          { Get-DCHealth       -TargetInfo $t }
            'ReplicationStatus' { Get-ReplicationStatus -TargetInfo $t }

            'LogonFailures'     { Get-LogonFailures  -TargetInfo $t -Hours $Hours -User $User }
            'LocalAdmins'       { Get-LocalAdmins    -TargetInfo $t }
            'DefenderStatus'    { Get-DefenderStatus -TargetInfo $t }
            'AuditPolicy'       { Get-AuditPolicy    -TargetInfo $t }

            'NetworkConfig'     { Get-NetworkConfig  -TargetInfo $t }
            'PortTest'          { Test-Port          -TargetInfo $t -Destination $Destination -Port $Ports }
            'FirewallRules'     { Get-FirewallRules  -TargetInfo $t -Port $Port -Direction $Direction }
            'TlsTest'           { Test-TLSHandshake  -TargetInfo $t -Destination $Destination -Port $Port }
            'TraceRoute'        { Get-TraceRoute     -TargetInfo $t -Destination $Destination -MaxHops $MaxHops }

            'ShareAccess'       { Get-ShareAccess    -TargetInfo $t -Share $Share -User $User }
            'OpenFiles'         { Get-OpenFiles      -TargetInfo $t -User $User -ClientComputer $ClientComputer -PathLike $PathLike }
            'DFSNHealth'        { Get-DFSNHealth     -TargetInfo $t -Namespace $Namespace }
            'DFSRBacklog'       { Get-DFSRBacklog    -TargetInfo $t -WarnThreshold $WarnThreshold -FailThreshold $FailThreshold }
            'FSRMQuotas'        { Get-FSRMQuotaUsage -TargetInfo $t -WarnPct $WarnPct -FailPct $FailPct }

            'ServiceDeps'       { Get-ServiceDeps    -TargetInfo $t -Name $Name }
            'ServiceCrashes'    {
                $a = @{ TargetInfo=$t; Hours=$Hours }
                if ($Name) { $a.Name=$Name }; if ($IncludeStateChanges) { $a.IncludeStateChanges=$true }
                Get-ServiceCrashes @a
            }
            'ServiceRepair'     {
                $a = @{ TargetInfo=$t; Name=$Name; Operation=$Operation }
                if ($StartType) { $a.StartType=$StartType }
                if ($Apply)     { $a.Apply=$true }
                Repair-Service @a
            }

            'DNSResolution'     { $a = @{ TargetInfo=$t; Name=$Name }; if ($DnsServer) { $a.Server=$DnsServer }; Test-DNSResolution @a }
            'DNSZoneHealth'     { Get-DNSZoneHealth  -TargetInfo $t }
            'StaleDNSRecords'   { Get-StaleDNSRecords -TargetInfo $t -Zone $Zone -Days $Days }
            'DNSForwarders'     { Test-DNSForwarders -TargetInfo $t -TestDomain $TestDomain }

            'DHCPScopeHealth'   { Get-DHCPScopeHealth -TargetInfo $t -WarnPct $WarnPct -FailPct $FailPct }
            'DHCPLeases'        { Get-DHCPLeases     -TargetInfo $t -HostLike $HostLike -MacLike $MacLike -ScopeId $ScopeId }
            'DHCPFailover'      { Test-DHCPFailover  -TargetInfo $t }

            'GPOApplied'        { $a = @{ TargetInfo=$t; Scope=$Scope }; if ($User) { $a.User=$User }; Get-GPOApplied @a }
            'GPOReport'         { Get-GPOReport      -TargetInfo $t -GpoName $GpoName }
            'GPOCompare'        { Compare-GPOApplied -TargetInfo $t -UserA $User -UserB $UserB }

            'DiskHealth'        { Get-DiskHealth     -TargetInfo $t }
            'VolumeUsage'       { Get-VolumeUsage    -TargetInfo $t -WarnPct $WarnPct -FailPct $FailPct }
            'StoragePoolHealth' { Get-StoragePoolHealth -TargetInfo $t }
            'ISCSISessions'     { Get-ISCSISessions  -TargetInfo $t }

            'ExpiringCerts'     { Get-ExpiringCerts  -TargetInfo $t -WarnDays $WarnDays -FailDays $FailDays }
            'IISBindingCerts'   { Get-IISBindingCerts -TargetInfo $t -WarnDays $WarnDays -FailDays $FailDays }
            'CAHealth'          { Get-CAHealth       -TargetInfo $t }

            'IISState'          { Get-IISState       -TargetInfo $t }
            'IISRepairPool'     { $a = @{ TargetInfo=$t; Name=$Name; Operation=$Operation }; if ($Apply) { $a.Apply=$true }; Repair-AppPool @a }
            'IISLogs'           { $a = @{ TargetInfo=$t; Site=$Site; Lines=$Lines }; if ($Filter) { $a.Filter=$Filter }; Get-IISLogs @a }

            'SQLInstances'      { Get-SQLInstances   -TargetInfo $t }
            'SQLConnect'        { Test-SQLConnectivity -TargetInfo $t -Server $Server -Database $Database }
            'SQLJobFailures'    { Get-SQLJobFailures -TargetInfo $t -Server $Server -Days $Days }
            'SQLDatabaseState'  { Get-SQLDatabaseState -TargetInfo $t -Server $Server }

            'PendingUpdates'    { Get-PendingUpdates -TargetInfo $t }
            'WUAHealth'         { Get-WUAHealth      -TargetInfo $t }
            'SCCMClientState'   { Get-SCCMClientState -TargetInfo $t }

            'TopProcesses'      { Get-TopProcesses   -TargetInfo $t -TopN $TopN -SampleSeconds $Interval }
            'PerfSnapshot'      { Get-PerfSnapshot   -TargetInfo $t -Samples $Samples -Interval $Interval }
            'DiskIO'            { Get-DiskIO         -TargetInfo $t -Samples $Samples -Interval $Interval }

            'PrintQueueState'   { Get-PrintQueueState -TargetInfo $t }
            'PrinterDrivers'    { Get-PrinterDrivers -TargetInfo $t }
            'RepairSpooler'     { Repair-Spooler     -TargetInfo $t -Apply:$Apply }

            'TaskFailures'      { Get-TaskFailures   -TargetInfo $t }
            'TaskHistory'       { Get-TaskHistory    -TargetInfo $t -TaskName $TaskName -Hours $Hours }

            'RDPReach'          { Test-RDPReach      -TargetInfo $t -Destination $Destination -User $User }
            'RDSSessionHosts'   { Get-RDSSessionHosts -TargetInfo $t }
            'RDLicenseState'    { Get-RDLicenseState -TargetInfo $t }

            'WSBStatus'         { Get-WSBStatus      -TargetInfo $t }
            'VeeamJobStatus'    { Get-VeeamJobStatus -TargetInfo $t }
            'AzureBackupStatus' { Get-AzureBackupStatus -TargetInfo $t }

            'VMInventory'       { Get-VMInventory    -TargetInfo $t }
            'VMReplicaHealth'   { Get-VMReplicaHealth -TargetInfo $t }
            'VMCheckpoints'     { Get-VMCheckpoints  -TargetInfo $t -Days $Days }
            'RepairVM'          { Repair-VM          -TargetInfo $t -Name $Name -Operation $Operation -Apply:$Apply }

            'ClusterHealth'     { Get-ClusterHealth  -TargetInfo $t }
            'ClusterEvents'     { Get-ClusterEvents  -TargetInfo $t -Hours $Hours }
            'ClusterNetworks'   { Test-ClusterNetworks -TargetInfo $t }
        }
    }
} catch {
    Write-SysAdminLog "FATAL: $($_.Exception.Message)" -Level ERROR
    $results = @(New-SysAdminResult -Name 'Fatal error' -Status 'ERROR' -Notes $_.Exception.Message -Category 'Fatal' -Target $Target)
}

$report = New-SysAdminReport `
    -Action $Action -Target $Target -Results $results `
    -Ticket $Ticket -User $User -StartTime $startTime `
    -OpenInBrowser:(-not $NoBrowser)

Write-SysAdminLog ("Summary: OK={0} WARN={1} FAIL={2} ERROR={3} INFO={4}" -f `
    $report.Summary.OK, $report.Summary.WARN, $report.Summary.FAIL, $report.Summary.ERROR, $report.Summary.INFO)
Write-SysAdminLog "HTML: $($report.HtmlPath)"
Write-SysAdminLog "JSON: $($report.JsonPath)"

if ($report.Summary.FAIL  -gt 0) { exit 2 }
if ($report.Summary.ERROR -gt 0) { exit 3 }
if ($report.Summary.WARN  -gt 0) { exit 1 }
exit 0
