# Test-SQLConnectivity.ps1
# SqlClient smoke test — connect + run SELECT @@VERSION.

function Test-SQLConnectivity {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Server,
        [string]$Database = 'master',
        [int]$TimeoutSec = 5
    )

    $target = $TargetInfo.Target

    $block = {
        param($Server, $Database, $TimeoutSec)
        $cs = "Server=$Server;Database=$Database;Integrated Security=True;Connection Timeout=$TimeoutSec"
        $conn = New-Object System.Data.SqlClient.SqlConnection $cs
        try {
            $conn.Open()
            $cmd = $conn.CreateCommand()
            $cmd.CommandText = 'SELECT @@VERSION'
            $ver = $cmd.ExecuteScalar()
            return [PSCustomObject]@{ OK=$true; Version=$ver; Error=$null }
        } catch {
            return [PSCustomObject]@{ OK=$false; Version=$null; Error=$_.Exception.Message }
        } finally {
            try { $conn.Close() } catch {}
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Server, $Database, $TimeoutSec

    $r = New-SysAdminResult -Name "SQL $Server/$Database" `
        -Status $(if ($data.OK) { 'OK' } else { 'FAIL' }) `
        -Notes $(if ($data.OK) { ($data.Version -replace '\s+',' ') } else { $data.Error }) `
        -Category 'Connectivity' -Target $target
    return @($r)
}
