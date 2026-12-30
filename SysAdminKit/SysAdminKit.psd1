@{
    RootModule        = 'SysAdminKit.psm1'
    ModuleVersion     = '1.0.0'
    GUID              = 'b4f0a4d2-9e2a-4f5a-9b62-7a11f01d6e27'
    Author            = 'SamukeloMagagula'
    CompanyName       = 'Logicalis SA'
    Description       = 'Windows server diagnostics toolkit for L1/L2 ticket triage. CLI first, remote-capable over PS Remoting, produces HTML + JSON reports tagged by ticket.'
    PowerShellVersion = '5.1'
    FunctionsToExport = @(
        'New-SysAdminResult',
        'Get-SysAdminColor',
        'Write-SysAdminLog',
        'Test-SysAdminTarget',
        'Invoke-SysAdminRemote',
        'ConvertTo-SysAdminHtmlSafe',
        'New-SysAdminReport',
        'Test-SysAdminElevated',
        'Test-SysAdminADAvailable'
    )
    VariablesToExport = 'Defaults'
    CmdletsToExport   = @()
    AliasesToExport   = @()
}
