# SysAdminKit

A PowerShell toolkit for triaging the kinds of tickets that land in a Windows
server L1/L2 queue. One dispatcher, 79 actions across 22 domains, local or
remote via PS Remoting, HTML + JSON reports per run.

Built for Windows PowerShell 5.1 (the default on Windows Server) and tested on
Windows 10/11 + Server 2016 through 2022. No third-party modules required.

## Quick start

```powershell
# clone and import
git clone git@github.com:SamukeloMagagula/PowerShell_Scripting.git
cd PowerShell_Scripting\SysAdminKit
Import-Module .\SysAdminKit.psd1

# run against the local box
.\Invoke-SysAdmin.ps1 -Action ServerAudit

# run against a remote server (uses WinRM)
.\Invoke-SysAdmin.ps1 -Action LogonFailures -ComputerName dc01.contoso.local
```

Every run drops a timestamped HTML report and matching JSON into
`Documents\SysAdminKit\Reports\`. The HTML is self-contained and safe to
paste into a ticket.

## Actions

Pass one with `-Action`. The 79 actions are grouped by domain:

| Domain           | Actions                                                                                   |
| ---------------- | ----------------------------------------------------------------------------------------- |
| ActiveDirectory  | UserTroubles, GroupMembers, DCHealth, ReplicationStatus, FSMORoles, ADTrust, RepairADUser |
| Audit            | ServerAudit, InventoryReport, BaselineDrift                                               |
| Backup           | WSBStatus, VeeamJobStatus, AzureBackupStatus, BackupAge                                   |
| Certificates     | ExpiringCerts, IISBindingCerts, CAHealth                                                  |
| Cluster          | ClusterHealth, ClusterEvents, ClusterNetworks                                             |
| DHCP             | DHCPScopeHealth, DHCPLeases, DHCPFailover                                                 |
| DNS              | DNSResolution, DNSZoneHealth, StaleDNSRecords, DNSForwarders                              |
| Events           | EventSummary, EventsByTime, ExportEventChannel                                            |
| FileServices     | ShareAccess, OpenFiles, DFSNHealth, DFSRBacklog, FSRMQuotaUsage                           |
| GPO              | GPOApplied, GPOReport, CompareGPOApplied                                                  |
| HyperV           | VMInventory, VMReplicaHealth, VMCheckpoints, RepairVM                                     |
| IIS              | IISState, IISRepairPool, IISLogs                                                          |
| Networking       | NetworkConfig, TestPort, FirewallRules, TLSHandshake, TraceRoute                          |
| Performance      | TopProcesses, PerfSnapshot, DiskIO                                                        |
| PrintServices    | PrintQueueState, PrinterDrivers, RepairSpooler                                            |
| RemoteAccess     | RDPReach, RDSSessionHosts, RDLicenseState                                                 |
| ScheduledTasks   | TaskFailures, TaskHistory                                                                 |
| Security         | LogonFailures, LocalAdmins, DefenderStatus, AuditPolicy                                   |
| Services         | ServiceDeps, ServiceCrashes, ServiceRepair                                                |
| SQL              | SQLInstances, SQLConnectivity, SQLJobFailures, SQLDatabaseState                           |
| Storage          | DiskHealth, VolumeUsage, StoragePoolHealth, ISCSISessions                                 |
| Updates          | PendingUpdates, WUAHealth, SCCMClientState                                                |

For a per-domain breakdown of the tickets each tool is meant to catch, see the
`_ROADMAP.txt` file inside each folder under `SysAdminKit/tools/`.

## Mutating actions are DRY-RUN by default

Five actions can change state on a target:

- `ServiceRepair`
- `RepairADUser`
- `IISRepairPool`
- `RepairSpooler`
- `RepairVM`

Without `-Apply`, these only report what *would* happen. Pass `-Apply` to
actually make the change. The report includes before/after state rows so the
change is auditable.

```powershell
# plan only
.\Invoke-SysAdmin.ps1 -Action ServiceRepair -ComputerName fs01 -ServiceName Spooler

# actually act
.\Invoke-SysAdmin.ps1 -Action ServiceRepair -ComputerName fs01 -ServiceName Spooler -Apply
```

## Exit codes

- `0` - OK
- `1` - WARN (findings worth a look but nothing broken)
- `2` - FAIL (something is broken on the target)
- `3` - ERROR (the tool itself could not run)

Useful for wiring into Task Scheduler or a monitoring agent.

## Requirements

- Windows PowerShell 5.1+
- For remote use: PS Remoting enabled on the target (`Enable-PSRemoting`), and
  the account running the toolkit must have WinRM access.
- Some actions need role modules on the target (ActiveDirectory, DHCP, DNS,
  Hyper-V, Cluster, GPO, IIS, Veeam). Missing modules are reported as a WARN,
  not a crash.
- Elevated PowerShell is recommended; a few actions warn when run
  non-elevated.

## Layout

```
SysAdminKit/
  Invoke-SysAdmin.ps1     # CLI dispatcher
  SysAdminKit.psm1        # shared engine (result shape, reporting, remoting)
  SysAdminKit.psd1        # module manifest
  tools/
    <Domain>/
      <Tool>.ps1
      _ROADMAP.txt        # tickets this domain covers
```

Each tool file defines a single function returning uniform result objects
(`Timestamp, Target, Category, Name, Status, Notes`). That shape is what
makes the HTML/JSON reporting work without per-tool glue.

## License

MIT.
