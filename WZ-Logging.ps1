# Server logs: where they are written, how they are read back for /system/logs, and how
# secrets are kept out of what the page shows.
#
# Dot-sourced by WZ-Server-Core.ps1 (to start logging) and read as text by
# module/System/routes.ps1 (the Server Logs page runs it with $using, like WZ-Modules.ps1).
#
# Logs are JSON lines, one entry per line, in ./log (gitignored), one file per log per day:
#   log/server_2026-12-17.log    messages from the server and modules (Write-WZLog)
#   log/errors_2026-12-17.log    Pode's error log: route exceptions, failed scripts, warnings
#   log/requests_2026-12-17.log  every web request, only while turned on from the page
# An entry is { t, lvl, log, src, msg, detail }. Files older than $WZLogMaxDays are deleted.

$WZLogDir = './log'
$WZLogMaxDays = 14
$WZLogNames = @('server', 'errors', 'requests')
$WZLogLevels = @('Debug', 'Info', 'Warning', 'Error')

# Sets up Pode's error logging, web request logging and the lock used by Write-WZLog.
# Called once per start (also after Restart-PodeServer, which clears Pode's loggers).
function Initialize-WZLogging {
    if (-not (Test-Path $WZLogDir -PathType Container)) { New-Item -ItemType Directory -Path $WZLogDir | Out-Null }
    try { New-PodeLockable -Name 'WZLogLock' } catch { }
    Remove-WZOldLogs

    # Pode's own error log. -Raw hands the method the error as a hashtable, so it can be
    # written as one JSON line instead of Pode's multi-line text. It still prints to the
    # terminal (and so to the journal under systemd) as before.
    # Write-WZLog is defined in WZ-Server-Core.ps1, so Pode makes it available in every
    # runspace, including the logging one this method runs in.
    $method = New-PodeLoggingMethod -Custom -ScriptBlock {
        param($item)
        foreach ($e in @($item)) {
            if ($null -eq $e) { continue }
            $lvl = switch ([string]$e.Level) { 'Informational' { 'Info' } 'Verbose' { 'Debug' } default { [string]$e.Level } }
            $date = if ($e.Date -is [datetime]) { $e.Date } else { [datetime]::Now }
            Write-WZLog -Log 'errors' -Level $lvl -Source ([string]$e.Category) -Message ([string]$e.Message) -Detail ([string]$e.StackTrace) -Date $date
        }
    }
    $method | Enable-PodeErrorLogging -Raw -Levels Error, Warning, Informational

    # Web requests. Any answer of 400 or more goes in the server log. Every request goes in
    # the requests log while Pode state WZLogRequestsUntil is in the future (set on the page).
    Add-PodeEndware -ScriptBlock {
        try {
            $code = [int]$WebEvent.Response.StatusCode
            $until = Get-PodeState -Name 'WZLogRequestsUntil'
            $all = ($until -and ([datetime]$until -gt [datetime]::Now))
            if ($code -lt 400 -and -not $all) { return }
            $req = $WebEvent.Request
            $ip = try { $req.RemoteEndPoint.Address.IPAddressToString } catch { '' }
            $msg = '{0} {1} {2}' -f $WebEvent.Method.ToUpperInvariant(), $WebEvent.Path, $code
            if ($all) {
                $ms = if ($WebEvent.Timestamp) { [int]([datetime]::UtcNow - $WebEvent.Timestamp.ToUniversalTime()).TotalMilliseconds } else { $null }
                $detail = "$($req.UserAgent)"
                if ($null -ne $ms) { $msg += " ($ms ms)" }
                Write-WZLog -Log 'requests' -Source $ip -Message $msg -Detail $detail -Level $(if ($code -ge 500) { 'Error' } elseif ($code -ge 400) { 'Warning' } else { 'Info' }) -NoTerminal
            }
            if ($code -ge 400 -and -not ($code -eq 404 -and $WebEvent.Path -eq '/favicon.ico')) {
                Write-WZLog -Source 'web' -Message "$msg from $ip" -Level $(if ($code -ge 500) { 'Error' } else { 'Warning' }) -NoTerminal
            }
        } catch { }
    }
}

function Remove-WZOldLogs {
    if (-not (Test-Path $WZLogDir)) { return }
    $cut = [datetime]::Now.Date.AddDays(-$WZLogMaxDays)
    foreach ($f in Get-WZLogFiles) {
        if ($f.Date -lt $cut) { Remove-Item -LiteralPath $f.Path -Force -ErrorAction SilentlyContinue }
    }
}

# Log files in ./log written by this server, newest first.
function Get-WZLogFiles {
    if (-not (Test-Path $WZLogDir)) { return @() }
    $out = foreach ($f in Get-ChildItem -Path $WZLogDir -Filter '*.log' -File) {
        if ($f.Name -match '^(?<log>[a-z]+)_(?<d>\d{4}-\d{2}-\d{2})\.log$' -and $WZLogNames -contains $Matches.log) {
            [pscustomobject]@{
                Name = $f.Name; Path = $f.FullName; Log = $Matches.log; Size = $f.Length
                Date = [datetime]::ParseExact($Matches.d, 'yyyy-MM-dd', [cultureinfo]::InvariantCulture)
                Modified = $f.LastWriteTime
            }
        }
    }
    return @($out | Sort-Object Date, Name -Descending)
}

# Values that must never be shown: the Beefweb password, FreeKiosk API keys, E-stop key and field Pi keys, read from
# the data files that hold them, so a log line that happens to contain one is masked.
function Get-WZLogSecrets {
    $secrets = [System.Collections.Generic.List[string]]::new()
    if (Test-Path './data/config.json') {
        try {
            $cfg = Get-Content './data/config.json' -Raw | ConvertFrom-Json
            if ($cfg.BeefwebPassword) {
                $secrets.Add([string]$cfg.BeefwebPassword)
                $secrets.Add([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($cfg.BeefwebUser):$($cfg.BeefwebPassword)")))
            }
        } catch { }
    }
    if (Test-Path './data/freekiosk.json') {
        try {
            $fk = Get-Content './data/freekiosk.json' -Raw | ConvertFrom-Json
            foreach ($k in @($fk.kiosks)) { if ($k.apiKey) { $secrets.Add([string]$k.apiKey) } }
        } catch { }
    }
    if (Test-Path './data/estop.json') {
        try {
            $es = Get-Content './data/estop.json' -Raw | ConvertFrom-Json
            if ($es.key) { $secrets.Add([string]$es.key) }
        } catch { }
    }
    if (Test-Path './data/fieldpis.json') {
        try {
            $fp = Get-Content './data/fieldpis.json' -Raw | ConvertFrom-Json
            foreach ($p in @($fp.pis)) { if ($p.key) { $secrets.Add([string]$p.key) } }
        } catch { }
    }
    # longest first, so a secret that contains another is masked whole
    return @($secrets | Where-Object { $_.Length -ge 3 } | Select-Object -Unique | Sort-Object Length -Descending)
}

# Masks secrets in a piece of log text: the known values above, plus anything written as
# password=..., apiKey: ..., token=..., or an HTTP Basic/Bearer credential.
function Protect-WZLogText {
    param([string]$Text, [string[]]$Secrets)
    if ([string]::IsNullOrEmpty($Text)) { return $Text }
    foreach ($s in $Secrets) {
        if ($Text.Contains($s)) { $Text = $Text.Replace($s, '********') }
    }
    $Text = $Text -replace '(?i)\b(password|passwd|pwd|pass|api[_-]?key|x-api-key|access[_-]?key|token|secret)(\\?["'']?\s*[:=]\s*\\?["'']?)[^\s"''\\,;&]+', '$1$2********'
    $Text = $Text -replace '(?i)\b(Basic|Bearer)\s+[A-Za-z0-9+/=._-]{8,}', '$1 ********'
    return $Text
}

# Reads log entries, newest first.
#   Logs    which logs ('server', 'errors', 'requests')
#   Hours   how far back to look
#   Level   lowest level to keep (Debug, Info, Warning, Error)
#   Text    keep entries containing this text (any case)
#   Limit   most entries to return
# Returns @{ entries; truncated; scanned }. Every entry has secrets masked.
function Read-WZLogEntries {
    param(
        [string[]]$Logs = $WZLogNames,
        [double]$Hours = 24,
        [string]$Level = 'Debug',
        [string]$Text = '',
        [int]$Limit = 500
    )
    $secrets = Get-WZLogSecrets
    $since = [datetime]::Now.AddHours(-$Hours)
    $minLevel = [math]::Max(0, [array]::IndexOf($WZLogLevels, $Level))
    $keepLevels = @($WZLogLevels[$minLevel..($WZLogLevels.Count - 1)])
    $files = @(Get-WZLogFiles | Where-Object { $Logs -contains $_.Log -and $_.Date -ge $since.Date -and $_.Modified -ge $since })

    $all = [System.Collections.Generic.List[object]]::new()
    $scanned = 0
    foreach ($f in $files) {
        try {
            $fs = [System.IO.File]::Open($f.Path, 'Open', 'Read', 'ReadWrite, Delete')
            $sr = [System.IO.StreamReader]::new($fs)
            $content = $sr.ReadToEnd()
            $sr.Dispose()
        } catch { continue }
        foreach ($line in $content.Split("`n")) {
            if ($line.Length -lt 2) { continue }
            $scanned++
            $line = Protect-WZLogText $line $secrets
            if ($Text -and $line.IndexOf($Text, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
            try { $e = $line | ConvertFrom-Json } catch { continue }
            if ($keepLevels -notcontains [string]$e.lvl) { continue }
            # ConvertFrom-Json turns "t" into a DateTime; keep the text as written, with its offset
            if ($line -notmatch '"t":"([^"]+)"') { continue }
            $ts = $Matches[1]
            $t = [datetime]::MinValue
            if (-not [datetime]::TryParse($ts, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$t)) { continue }
            if ($t -lt $since) { continue }
            $all.Add([pscustomobject]@{ t = $ts; time = $t; lvl = [string]$e.lvl; log = [string]$e.log; src = [string]$e.src; msg = [string]$e.msg; detail = [string]$e.detail })
        }
    }
    $sorted = @($all | Sort-Object time -Descending)
    $truncated = $sorted.Count -gt $Limit
    if ($truncated) { $sorted = @($sorted[0..($Limit - 1)]) }
    return @{
        entries   = @($sorted | Select-Object t, lvl, log, src, msg, detail)
        truncated = $truncated
        matched   = $all.Count
        scanned   = $scanned
    }
}

# Plain text for a download: oldest first, one entry per line, detail indented below it.
function ConvertTo-WZLogText {
    param([object[]]$Entries)
    $sb = [System.Text.StringBuilder]::new()
    foreach ($e in ($Entries | Sort-Object t)) {
        $src = if ($e.src -and $e.src -ne $e.log) { "$($e.log)/$($e.src)" } else { $e.log }
        [void]$sb.AppendLine(('{0} [{1}] [{2}] {3}' -f $e.t, $e.lvl, $src, $e.msg))
        if ($e.detail) {
            foreach ($d in ($e.detail -split "`r?`n")) { if ($d) { [void]$sb.AppendLine("    $d") } }
        }
    }
    return $sb.ToString()
}

# Turns the page's query string into Read-WZLogEntries arguments, refusing anything odd.
#   log=all|server|errors|requests  level=Debug|Info|Warning|Error  hours=1..336  q=text  limit=1..50000
function Get-WZLogQuery {
    param($Query, [int]$MaxLimit = 2000)
    $logs = $WZLogNames
    if ($Query['log'] -and $WZLogNames -contains [string]$Query['log']) { $logs = @([string]$Query['log']) }
    $level = 'Debug'
    if ($Query['level'] -and $WZLogLevels -contains [string]$Query['level']) { $level = [string]$Query['level'] }
    $hours = 24.0
    $h = 0.0
    if ($Query['hours'] -and [double]::TryParse([string]$Query['hours'], [System.Globalization.NumberStyles]::Float, [cultureinfo]::InvariantCulture, [ref]$h)) {
        $hours = [math]::Min([math]::Max($h, 0.1), 24 * $WZLogMaxDays)
    }
    $limit = 500
    $n = 0
    if ($Query['limit'] -and [int]::TryParse([string]$Query['limit'], [ref]$n)) { $limit = [math]::Min([math]::Max($n, 1), $MaxLimit) }
    $text = [string]$Query['q']
    if ($text.Length -gt 200) { $text = $text.Substring(0, 200) }
    return @{ Logs = $logs; Level = $level; Hours = $hours; Text = $text.Trim(); Limit = $limit }
}

# systemd journal of the wz-server service, when this machine has one.
# Returns @{ available; reason; lines[] } with secrets masked.
function Read-WZJournal {
    param([int]$Lines = 300, [string]$Text = '', [string]$Unit = 'wz-server.service')
    $r = @{ available = $false; reason = ''; unit = $Unit; lines = @() }
    if (-not $IsLinux) { $r.reason = 'The journal is only on Linux.'; return $r }
    if (-not (Get-Command journalctl -CommandType Application -ErrorAction SilentlyContinue)) { $r.reason = 'journalctl is not installed on this machine.'; return $r }
    $underService = ($env:WZ_SERVICE -eq 'wz-server')
    if (-not $underService -and -not (Test-Path "/etc/systemd/system/$Unit")) {
        $r.reason = 'The wz-server service is not installed, so there is no journal for it. Install it on Server Admin.'
        return $r
    }
    $psi = [System.Diagnostics.ProcessStartInfo]::new('journalctl')
    foreach ($a in @('-u', $Unit, '--no-pager', '-o', 'short-iso', '-n', [string]$Lines)) { $psi.ArgumentList.Add($a) }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.Environment['LC_ALL'] = 'C'
    $psi.Environment['SYSTEMD_COLORS'] = '0'
    try { $p = [System.Diagnostics.Process]::Start($psi) } catch { $r.reason = "journalctl could not be started: $($_.Exception.Message)"; return $r }
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit(20000)) { try { $p.Kill($true) } catch { }; $r.reason = 'journalctl took longer than 20 seconds.'; return $r }
    $p.WaitForExit()
    if ($p.ExitCode -ne 0) { $r.reason = ("journalctl failed: " + $errTask.Result.Trim()); return $r }
    $secrets = Get-WZLogSecrets
    $out = foreach ($l in ($outTask.Result -split "`r?`n")) {
        if (-not $l) { continue }
        $l = Protect-WZLogText $l $secrets
        if ($Text -and $l.IndexOf($Text, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
        $l
    }
    $r.available = $true
    $r.lines = @($out)
    return $r
}
