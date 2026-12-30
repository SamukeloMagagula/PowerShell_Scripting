# Get-GPOReport.ps1
# HTML report for a specific GPO. Saved alongside the SysAdminKit HTML report.

function Get-GPOReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$GpoName
    )

    $target = $TargetInfo.Target

    $block = {
        param($GpoName)
        if (-not (Get-Command Get-GPOReport -ErrorAction SilentlyContinue)) {
            return [PSCustomObject]@{ Error = 'GroupPolicy module not available. Install RSAT: GroupPolicy Management Tools.'; Html = $null }
        }
        try {
            $html = Get-GPOReport -Name $GpoName -ReportType Html -ErrorAction Stop
            return [PSCustomObject]@{ Error = $null; Html = $html }
        } catch {
            return [PSCustomObject]@{ Error = $_.Exception.Message; Html = $null }
        }
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $GpoName

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($data.Error) { & $add $GpoName 'ERROR' $data.Error 'Collection'; return $results }

    # Save GPO report next to our reports folder
    $reportsDir = $Defaults.ReportRoot
    $filename = "GPO_$($GpoName -replace '[^A-Za-z0-9._-]','_')_$(Get-Date -Format yyyyMMdd_HHmmss).html"
    $full = Join-Path $reportsDir $filename
    $data.Html | Out-File -FilePath $full -Encoding utf8
    & $add $GpoName 'INFO' "GPO HTML saved to: $full" 'Report'
    return $results
}
