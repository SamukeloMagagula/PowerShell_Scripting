# Get-FirewallRules.ps1
# Firewall profile state + rules matching a port/direction filter.
# Use case: "Is the firewall blocking X?" — show the profile state AND any rule
# (allow or block) that touches the port in question.

function Get-FirewallRules {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [int]$Port,
        [ValidateSet('Inbound','Outbound','Any')][string]$Direction = 'Any',
        [int]$Limit = 30
    )

    $target = $TargetInfo.Target

    $block = {
        param($Port, $Direction, $Limit)

        $out = [ordered]@{}
        try {
            $out.Profiles = Get-NetFirewallProfile -ErrorAction Stop |
                Select-Object Name, Enabled, DefaultInboundAction, DefaultOutboundAction
        } catch { $out.Profiles = @(); $out.ProfileError = $_.Exception.Message }

        if ($Port -gt 0) {
            try {
                $portFilters = Get-NetFirewallPortFilter -ErrorAction Stop |
                    Where-Object { $_.LocalPort -eq $Port -or $_.LocalPort -eq 'Any' -or $_.LocalPort -like "*$Port*" }

                $ruleIds = $portFilters | Select-Object -ExpandProperty InstanceID -Unique
                $rules = foreach ($id in $ruleIds) {
                    $r = Get-NetFirewallRule -Name $id -ErrorAction SilentlyContinue
                    if ($r -and ($Direction -eq 'Any' -or $r.Direction -eq $Direction) -and $r.Enabled -eq 'True') {
                        [PSCustomObject]@{
                            Name        = $r.Name
                            DisplayName = $r.DisplayName
                            Direction   = $r.Direction.ToString()
                            Action      = $r.Action.ToString()
                            Profile     = $r.Profile.ToString()
                            Enabled     = [bool]$r.Enabled
                        }
                    }
                }
                $out.Rules = $rules | Select-Object -First $Limit
                $out.TotalMatched = ($rules | Measure-Object).Count
            } catch {
                $out.RuleError = $_.Exception.Message
                $out.Rules = @()
            }
        } else {
            $out.Rules = @()
            $out.TotalMatched = 0
        }

        return [PSCustomObject]$out
    }

    $data = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Port, $Direction, $Limit

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    # Profile state
    if ($data.ProfileError) {
        & $add 'Firewall profiles' 'ERROR' $data.ProfileError 'Profiles'
    } else {
        foreach ($p in $data.Profiles) {
            $st = if ($p.Enabled) { 'OK' } else { 'FAIL' }
            & $add "Profile: $($p.Name)" $st "Enabled=$($p.Enabled) InDefault=$($p.DefaultInboundAction) OutDefault=$($p.DefaultOutboundAction)" 'Profiles'
        }
    }

    # Port-matching rules
    if ($Port -gt 0) {
        if ($data.RuleError) {
            & $add "Rules for port $Port" 'ERROR' $data.RuleError 'Rules'
        } elseif ($data.TotalMatched -eq 0) {
            & $add "Rules for port $Port" 'WARN' "No enabled rules match port $Port ($Direction). Traffic will follow the profile default action." 'Rules'
        } else {
            & $add "Rules for port $Port" 'INFO' "$($data.TotalMatched) enabled rules match (showing first $Limit)" 'Rules'
            foreach ($r in $data.Rules) {
                $st = switch ($r.Action) { 'Allow' { 'OK' } 'Block' { 'FAIL' } default { 'INFO' } }
                & $add $r.DisplayName $st "$($r.Direction) $($r.Action), profiles=$($r.Profile)" 'Rules'
            }
        }
    }

    return $results
}
