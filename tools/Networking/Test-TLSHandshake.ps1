# Test-TLSHandshake.ps1
# Negotiate TLS against a host:port, report protocol version, cipher, and the
# served certificate chain (subject, issuer, NotAfter, SANs).
# Use case: "Partner says our cert is wrong / expired" or "TLS failing from SERVER01".

function Test-TLSHandshake {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$TargetInfo,
        [Parameter(Mandatory)][string]$Destination,
        [int]$Port = 443,
        [int]$TimeoutMs = 5000
    )

    $target = $TargetInfo.Target

    $block = {
        param($Destination, $Port, $TimeoutMs)

        $result = [ordered]@{
            Destination = $Destination
            Port        = $Port
            Connected   = $false
            Protocol    = $null
            Cipher      = $null
            Subject     = $null
            Issuer      = $null
            NotBefore   = $null
            NotAfter    = $null
            DaysLeft    = $null
            SANs        = $null
            ChainValid  = $null
            Error       = $null
        }

        $tcp  = New-Object System.Net.Sockets.TcpClient
        $ssl  = $null
        try {
            $iar = $tcp.BeginConnect($Destination, $Port, $null, $null)
            if (-not $iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false)) {
                $result.Error = "TCP connect timeout after ${TimeoutMs}ms"
                return [PSCustomObject]$result
            }
            $tcp.EndConnect($iar)
            $result.Connected = $true

            # Accept any cert so we can report on invalid ones too
            $ssl = New-Object System.Net.Security.SslStream($tcp.GetStream(), $false, ({ param($s,$c,$chain,$err) $true }))
            $ssl.AuthenticateAsClient($Destination)

            $result.Protocol = $ssl.SslProtocol.ToString()
            $result.Cipher   = "$($ssl.CipherAlgorithm)/$($ssl.HashAlgorithm)/$($ssl.KeyExchangeAlgorithm)"

            $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($ssl.RemoteCertificate)
            $result.Subject   = $cert.Subject
            $result.Issuer    = $cert.Issuer
            $result.NotBefore = $cert.NotBefore
            $result.NotAfter  = $cert.NotAfter
            $result.DaysLeft  = [int]($cert.NotAfter - (Get-Date)).TotalDays

            $sanExt = $cert.Extensions | Where-Object { $_.Oid.FriendlyName -eq 'Subject Alternative Name' }
            if ($sanExt) {
                $asn = New-Object System.Security.Cryptography.AsnEncodedData($sanExt.Oid, $sanExt.RawData)
                $result.SANs = $asn.Format($false)
            }

            $chain = New-Object System.Security.Cryptography.X509Certificates.X509Chain
            $result.ChainValid = $chain.Build($cert)
        } catch {
            $result.Error = $_.Exception.Message
        } finally {
            try { if ($ssl) { $ssl.Dispose() } } catch {}
            try { $tcp.Close() } catch {}
        }

        return [PSCustomObject]$result
    }

    $r = Invoke-SysAdminRemote -TargetInfo $TargetInfo -ScriptBlock $block -ArgumentList $Destination, $Port, $TimeoutMs

    $results = New-Object System.Collections.Generic.List[object]
    $add = { param($n,$s,$x,$c) $results.Add((New-SysAdminResult -Name $n -Status $s -Notes $x -Category $c -Target $target)) }

    if ($r.Error) {
        & $add "$Destination`:$Port" 'FAIL' $r.Error 'Handshake'
        return $results
    }

    & $add 'TCP connection' 'OK' "Connected to $Destination`:$Port" 'Handshake'

    $ps = switch -Wildcard ($r.Protocol) {
        'Tls13' { 'OK' }
        'Tls12' { 'OK' }
        'Tls11' { 'WARN' }
        'Tls'   { 'FAIL' }
        'Ssl*'  { 'FAIL' }
        default { 'INFO' }
    }
    & $add 'TLS Protocol' $ps $r.Protocol 'Handshake'
    & $add 'Cipher'       'INFO' $r.Cipher 'Handshake'

    $cs = if ($r.DaysLeft -lt 0)   { 'FAIL' }
          elseif ($r.DaysLeft -lt 14) { 'FAIL' }
          elseif ($r.DaysLeft -lt 45) { 'WARN' }
          else { 'OK' }
    & $add 'Cert NotAfter' $cs "$($r.NotAfter) ($($r.DaysLeft) days left)" 'Certificate'

    & $add 'Cert Subject' 'INFO' $r.Subject 'Certificate'
    & $add 'Cert Issuer'  'INFO' $r.Issuer  'Certificate'
    if ($r.SANs) { & $add 'Cert SANs' 'INFO' $r.SANs 'Certificate' }

    $vs = if ($r.ChainValid) { 'OK' } else { 'FAIL' }
    & $add 'Chain validation' $vs "Chain.Build returned $($r.ChainValid)" 'Certificate'

    return $results
}
