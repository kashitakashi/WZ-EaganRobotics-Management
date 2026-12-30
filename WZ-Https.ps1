# HTTPS: the server's self-signed certificate, and which HTTP requests go to HTTPS.
#
# Dot-sourced by server.ps1 (the first run makes the certificate) and by WZ-Server-Core.ps1
# (opens port 443 and sends HTTP there). On when "https" is true in data/server.json.
#
#   data/https/server.pfx   certificate and private key, read by this server only
#   data/https/server.crt   certificate alone, to install on devices that should trust it
#
# The certificate is kept between starts, because a new one makes every device warn again.
# To make a new one (after the server's IP address changed, say), delete data/https and restart.

$WZCertDir = './data/https'
# Apple devices refuse server certificates that are valid for longer than 825 days.
$WZCertDays = 824
$WZCertRenewDays = 30

# Paths that keep working over plain HTTP. The Raspberry Pi stop buttons and the software PLC
# post here several times a second. They do not follow redirects or trust this certificate, and
# losing them counts as a pressed E-stop.
$WZHttpPaths = @('/api/arena/estop')

# Names and addresses people may use to reach this server.
function Get-WZCertNames([string] $Server) {
    $names = [System.Collections.Generic.List[string]]::new()
    $names.Add('localhost')
    $names.Add([System.Net.Dns]::GetHostName())
    if ($Server -and $Server -notin @('*', '+', '0.0.0.0', '::')) { $names.Add($Server) }
    foreach ($nic in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        foreach ($a in $nic.GetIPProperties().UnicastAddresses) {
            if (-not $a.Address.IsIPv6LinkLocal) { $names.Add($a.Address.ToString()) }
        }
    }
    return @($names | Select-Object -Unique)
}

function New-WZCertificate([string] $Server) {
    $san = [System.Security.Cryptography.X509Certificates.SubjectAlternativeNameBuilder]::new()
    foreach ($n in Get-WZCertNames $Server) {
        $ip = $null
        if ([System.Net.IPAddress]::TryParse($n, [ref]$ip)) { $san.AddIpAddress($ip) } else { $san.AddDnsName($n) }
    }
    $rsa = [System.Security.Cryptography.RSA]::Create(2048)
    try {
        $req = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
            'CN=WZ Management Server', $rsa, [System.Security.Cryptography.HashAlgorithmName]::SHA256,
            [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $serverAuth = [System.Security.Cryptography.OidCollection]::new()
        $serverAuth.Add([System.Security.Cryptography.Oid]::new('1.3.6.1.5.5.7.3.1')) | Out-Null
        $req.CertificateExtensions.Add($san.Build())
        $req.CertificateExtensions.Add([System.Security.Cryptography.X509Certificates.X509BasicConstraintsExtension]::new($false, $false, 0, $true))
        $req.CertificateExtensions.Add([System.Security.Cryptography.X509Certificates.X509KeyUsageExtension]::new('DigitalSignature, KeyEncipherment', $true))
        $req.CertificateExtensions.Add([System.Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension]::new($serverAuth, $false))
        # starts a day early, for devices whose clock is behind
        $start = [DateTimeOffset]::UtcNow.AddDays(-1)
        $cert = $req.CreateSelfSigned($start, $start.AddDays($WZCertDays))
    } finally { $rsa.Dispose() }

    if (-not (Test-Path $WZCertDir)) { New-Item -ItemType Directory -Path $WZCertDir | Out-Null }
    $dir = (Resolve-Path $WZCertDir).Path
    if (-not $IsWindows) { chmod 700 $dir }   # before the key is written
    [System.IO.File]::WriteAllText((Join-Path $dir 'server.crt'), $cert.ExportCertificatePem() + "`n")
    # written whole, then moved, so a crash never leaves half a file
    $tmp = Join-Path $dir 'server.pfx.tmp'
    [System.IO.File]::WriteAllBytes($tmp, $cert.Export('Pfx'))
    if (-not $IsWindows) { chmod 600 $tmp }
    Move-Item -Path $tmp -Destination (Join-Path $dir 'server.pfx') -Force
    $cert.Dispose()
}

# The server's certificate, made first if there is none or it is about to expire. Throws when
# it cannot be made or read. Returns @{ Certificate; Created; Missing }, where Missing lists the
# current names and addresses of this machine that the certificate does not cover.
function Get-WZCertificate([string] $Server) {
    $path = Join-Path $WZCertDir 'server.pfx'
    $created = $false
    $read = { [System.Security.Cryptography.X509Certificates.X509Certificate2]::new((Resolve-Path $path).Path) }
    $cert = if (Test-Path $path) { & $read }
    if (-not $cert -or $cert.NotAfter -lt [datetime]::Now.AddDays($WZCertRenewDays)) {
        New-WZCertificate $Server
        $created = $true
        $cert = & $read
    }
    $missing = @(Get-WZCertNames $Server | Where-Object { -not $cert.MatchesHostname($_) })
    return @{ Certificate = $cert; Created = $created; Missing = $missing }
}
