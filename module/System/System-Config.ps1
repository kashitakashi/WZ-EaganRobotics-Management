# Server Config page helpers (/system/config): read, check, mask and save data/server.json.
# routes.ps1 reads this file once at startup and the config api/*.ps1 files run it with:
#   . ([scriptblock]::Create($using:SysConfigCode))
#
# server.ps1 reads data/server.json once per process, and WZ-Server-Core.ps1 reads it again on
# every start (a reload in place too), so most settings take effect only after a restart.

$SysConfigPath = './data/server.json'
$SysConfigBackupDir = './data/config-backups'
$SysConfigBackupKeep = 20
$SysConfigMaxBytes = 65536
# Shown instead of a secret value. Sending it back unchanged keeps the saved value.
$SysConfigMask = '********'

# The settings the server knows about, in the order the page shows them.
#   type     string | bool | modules (list of module folder names)
#   applies  restart (read when the server starts) | live (read again while running)
$SysConfigFields = @(
    [ordered]@{ key = 'server'; label = 'Web server address'; type = 'string'; required = $true; applies = 'restart'
        help = 'Address this server listens on, ports 80 and 443. Use * to listen on every network card, or one of this machine''s IP addresses.' }
    [ordered]@{ key = 'https'; label = 'Use HTTPS'; type = 'bool'; required = $false; applies = 'restart'
        help = 'Serve pages over HTTPS on port 443 with a self-signed certificate, and send HTTP visitors there. Browsers show a warning until the certificate is trusted.' }
    [ordered]@{ key = 'FMS'; label = 'FMS address'; type = 'string'; required = $true; applies = 'restart'
        help = 'Host name or IP address of the Cheesy/Freezy Arena FMS. The server connects to ws://<address>:8080/match_play/websocket.' }
    [ordered]@{ key = 'FMSConnect'; label = 'Connect to the FMS'; type = 'bool'; required = $false; applies = 'restart'
        help = 'Off runs the server without an FMS: no match status, scoring or automatic lights and music.' }
    [ordered]@{ key = 'stacklight'; label = 'Drive the stack lights'; type = 'bool'; required = $false; applies = 'live'
        help = 'Send match status to the stack light Pis (addresses on the Stack Light Setup page). Read on every FMS update, so no restart is needed.' }
    [ordered]@{ key = 'disabledModules'; label = 'Modules turned off'; type = 'modules'; required = $false; applies = 'restart'
        help = 'Modules this machine skips. A switch on the Modules page wins over this list.' }
)

# Key names that hold a secret. Their values are never sent to the browser.
$SysConfigSecretPattern = '(?i)(pass(word|wd)?$|^pwd$|secret|token|api[_-]?key|apikey|credential|private[_-]?key)'

function Test-SysConfigSecretKey([string]$Key) { return ($Key -match $SysConfigSecretPattern) }

# Reads a JSON text into an ordered hashtable. Throws with a readable message on bad JSON.
function ConvertFrom-SysConfigText([string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { throw 'The config is empty' }
    $trim = $Text.Trim()
    if (-not $trim.StartsWith('{')) { throw 'The config must be one JSON object, starting with {' }
    try { $obj = $trim | ConvertFrom-Json -AsHashtable -Depth 20 -ErrorAction Stop }
    catch { throw "Not valid JSON: $($_.Exception.Message)" }
    if ($obj -isnot [System.Collections.IDictionary]) { throw 'The config must be one JSON object, starting with {' }
    return $obj
}

# The config on disk, or $null when the file is missing. Throws when it is not valid JSON.
function Read-SysConfig([string]$Path = $SysConfigPath) {
    if (-not (Test-Path $Path)) { return $null }
    return ConvertFrom-SysConfigText (Get-Content -Path $Path -Raw)
}

function ConvertTo-SysConfigText($Config) { return ($Config | ConvertTo-Json -Depth 20) }

# A copy with every secret value replaced by the mask, so it can go to the browser.
# Also returns the paths (a.b.c) of the masked values.
function Protect-SysConfig($Value, [string]$Path = '', [System.Collections.Generic.List[string]]$Found) {
    if ($null -eq $Found) { $Found = [System.Collections.Generic.List[string]]::new() }
    if ($Value -is [System.Collections.IDictionary]) {
        $out = [ordered]@{}
        foreach ($k in $Value.Keys) {
            $p = if ($Path) { "$Path.$k" } else { [string]$k }
            $v = $Value[$k]
            if ((Test-SysConfigSecretKey $k) -and ($v -is [string]) -and $v -ne '') {
                $out[$k] = $SysConfigMask
                $Found.Add($p)
            } else {
                $out[$k] = Protect-SysConfig $v $p $Found
            }
        }
        return $out
    }
    if (($Value -is [System.Collections.IList]) -and ($Value -isnot [string])) {
        $list = [System.Collections.Generic.List[object]]::new()
        for ($i = 0; $i -lt $Value.Count; $i++) { $list.Add((Protect-SysConfig $Value[$i] "$Path[$i]" $Found)) }
        return , $list.ToArray()
    }
    return $Value
}

# Puts the saved secret back wherever the browser sent the mask unchanged.
# Returns the paths where the mask was sent but nothing is saved there.
function Restore-SysConfigSecrets($New, $Old, [string]$Path = '') {
    $missing = [System.Collections.Generic.List[string]]::new()
    if ($New -is [System.Collections.IDictionary]) {
        foreach ($k in @($New.Keys)) {
            $p = if ($Path) { "$Path.$k" } else { [string]$k }
            $oldV = $null
            if ($Old -is [System.Collections.IDictionary] -and $Old.Contains($k)) { $oldV = $Old[$k] }
            if ((Test-SysConfigSecretKey $k) -and ($New[$k] -is [string]) -and $New[$k] -eq $SysConfigMask) {
                if ($oldV -is [string] -and $oldV -ne '') { $New[$k] = $oldV } else { $missing.Add($p) }
            } else {
                foreach ($m in (Restore-SysConfigSecrets $New[$k] $oldV $p)) { $missing.Add($m) }
            }
        }
    } elseif (($New -is [System.Collections.IList]) -and ($New -isnot [string])) {
        for ($i = 0; $i -lt $New.Count; $i++) {
            $oldV = $null
            if (($Old -is [System.Collections.IList]) -and $i -lt $Old.Count) { $oldV = $Old[$i] }
            foreach ($m in (Restore-SysConfigSecrets $New[$i] $oldV "$Path[$i]")) { $missing.Add($m) }
        }
    }
    return , $missing.ToArray()
}

# IP addresses of this machine, for the "is this address mine" warning.
function Get-SysLocalAddresses {
    $ips = [System.Collections.Generic.List[string]]::new()
    try {
        foreach ($nic in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            foreach ($a in $nic.GetIPProperties().UnicastAddresses) { $ips.Add($a.Address.ToString()) }
        }
    } catch { }
    return , $ips.ToArray()
}

function Test-SysHostName([string]$Value) {
    $ip = $null
    if ([System.Net.IPAddress]::TryParse($Value, [ref]$ip)) { return $true }
    # RFC 1123 host name: labels of letters, digits and hyphens, separated by dots
    return ($Value.Length -le 253 -and $Value -match '^(?=.{1,253}$)([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*\.?$')
}

# Checks a config before it is saved. Returns @{ errors = @(@{key; message}); warnings = @(...) }.
#   ModuleNames  module folders that exist, for disabledModules
function Test-SysConfig($Config, [string[]]$ModuleNames = @()) {
    $errors = [System.Collections.Generic.List[object]]::new()
    $warnings = [System.Collections.Generic.List[object]]::new()
    function err($k, $m) { $errors.Add([ordered]@{ key = $k; message = $m }) }
    function warn($k, $m) { $warnings.Add([ordered]@{ key = $k; message = $m }) }

    $known = @($SysConfigFields | ForEach-Object { $_.key })
    foreach ($k in @($Config.Keys)) {
        # PowerShell reads these names in any case, so "fms" would quietly win or lose against "FMS".
        $match = $known | Where-Object { $_ -ieq $k -and $_ -cne $k } | Select-Object -First 1
        if ($match) { err $k "Write this setting as '$match' (same capitals)" }
    }

    foreach ($f in $SysConfigFields) {
        $k = $f.key
        $has = $Config.Contains($k)
        # plain assignment: an if expression would unroll a one-item list into a string
        $v = $null
        if ($has) { $v = $Config[$k] }
        if (-not $has -or $null -eq $v) {
            if ($f.required) { err $k "$($f.label) is required" }
            continue
        }
        switch ($f.type) {
            'string' {
                if ($v -isnot [string]) { err $k "$($f.label) must be text"; break }
                $s = $v.Trim()
                if ($s -ne $v) { err $k "$($f.label) has spaces at the start or end"; break }
                if ($s -eq '') { if ($f.required) { err $k "$($f.label) is required" }; break }
                if ($k -eq 'server') {
                    if ($s -in @('*', '+', '0.0.0.0', '::', 'localhost')) { break }
                    if (-not (Test-SysHostName $s)) { err $k "'$s' is not an IP address or host name"; break }
                    $ip = $null
                    if ([System.Net.IPAddress]::TryParse($s, [ref]$ip) -and -not ((Get-SysLocalAddresses) -contains $ip.ToString())) {
                        warn $k "$s is not an address of this machine, so the server may fail to start. Use * to listen on every address."
                    }
                } elseif ($k -eq 'FMS') {
                    if ($s -match '://|/|:\d+$') { err $k 'Give only the host name or IP address, without http://, a port or a path'; break }
                    if (-not (Test-SysHostName $s)) { err $k "'$s' is not an IP address or host name" }
                }
            }
            'bool' {
                if ($v -isnot [bool]) { err $k "$($f.label) must be true or false" }
            }
            'modules' {
                if (($v -isnot [System.Collections.IList]) -or ($v -is [string])) { err $k "$($f.label) must be a list of module names"; break }
                foreach ($m in $v) {
                    if ($m -isnot [string]) { err $k 'Every entry must be a module name in quotes'; continue }
                    if ($m -ceq 'System') { err $k 'System runs this page and cannot be turned off here'; continue }
                    if ($ModuleNames.Count -and -not ($ModuleNames -ccontains $m)) {
                        $near = $ModuleNames | Where-Object { $_ -ieq $m } | Select-Object -First 1
                        if ($near) { err $k "No module named '$m'. Did you mean '$near'?" }
                        else { err $k "No module named '$m'" }
                    }
                }
                if (@($v | Select-Object -Unique).Count -ne @($v).Count) { warn $k 'A module is listed more than once' }
            }
        }
    }
    if ($Config.Contains('FMSConnect') -and $Config['FMSConnect'] -eq $false -and $Config['stacklight'] -eq $true) {
        warn 'stacklight' 'Stack lights only change on FMS updates, so with Connect to the FMS off they stay as they are.'
    }
    return @{ errors = $errors.ToArray(); warnings = $warnings.ToArray() }
}

# One setting as compact JSON, '<none>' when it is not there, to compare two configs.
function Get-SysConfigValueText($Config, [string]$Key) {
    if (-not $Config -or -not $Config.Contains($Key)) { return '<none>' }
    return (ConvertTo-Json -InputObject $Config[$Key] -Depth 20 -Compress)
}

# Settings that differ between two configs and need a restart. Unknown settings count as
# restart settings, since whatever reads them most likely reads them at startup.
function Get-SysConfigPending($Now, $AtStart) {
    $live = @($SysConfigFields | Where-Object { $_.applies -eq 'live' } | ForEach-Object { $_.key })
    $keys = @(@($Now.Keys) + @(if ($AtStart) { $AtStart.Keys }) | Select-Object -Unique)
    $pending = foreach ($k in $keys) {
        if ($live -contains $k) { continue }
        if ((Get-SysConfigValueText $Now $k) -cne (Get-SysConfigValueText $AtStart $k)) { $k }
    }
    return @($pending)
}

function Get-SysConfigBackups {
    if (-not (Test-Path $SysConfigBackupDir)) { return , @() }
    return , @(Get-ChildItem -Path $SysConfigBackupDir -Filter 'server_*.json' -File |
        Sort-Object LastWriteTime, Name -Descending |
        ForEach-Object { [ordered]@{ name = $_.Name; time = $_.LastWriteTime.ToString('o'); size = $_.Length } })
}

# A backup file name from the browser, checked against the folder. Returns the full path or $null.
function Resolve-SysConfigBackup([string]$Name) {
    if ($Name -notmatch '^server_\d{8}-\d{6}(-\d+)?\.json$') { return $null }
    $p = Join-Path $SysConfigBackupDir $Name
    if (Test-Path $p -PathType Leaf) { return $p }
    return $null
}

# Copies the current file to data/config-backups/server_<time>.json, writes the new config to
# a temp file and moves it over server.json, so a crash never leaves half a file. Keeps the
# newest $SysConfigBackupKeep backups. Returns the backup name ('' when there was no file yet).
function Save-SysConfig($Config) {
    if (!(Test-Path ./data/)) { New-Item -ItemType Directory -Path ./data | Out-Null }
    $backup = ''
    if (Test-Path $SysConfigPath) {
        if (!(Test-Path $SysConfigBackupDir)) { New-Item -ItemType Directory -Path $SysConfigBackupDir | Out-Null }
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $backup = "server_$stamp.json"
        $n = 1
        while (Test-Path (Join-Path $SysConfigBackupDir $backup)) { $backup = "server_$stamp-$n.json"; $n++ }
        Copy-Item -Path $SysConfigPath -Destination (Join-Path $SysConfigBackupDir $backup)
        # Copy-Item keeps the old file's time; the list shows when the backup was made.
        (Get-Item (Join-Path $SysConfigBackupDir $backup)).LastWriteTime = Get-Date
        Get-ChildItem -Path $SysConfigBackupDir -Filter 'server_*.json' -File | Sort-Object LastWriteTime, Name -Descending |
            Select-Object -Skip $SysConfigBackupKeep | Remove-Item -Force -ErrorAction SilentlyContinue
    }
    $tmp = "$SysConfigPath.tmp"
    Set-Content -Path $tmp -Value (ConvertTo-SysConfigText $Config) -Encoding utf8NoBOM
    Move-Item -Path $tmp -Destination $SysConfigPath -Force
    return $backup
}
