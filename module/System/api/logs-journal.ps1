{
    # systemd journal of the wz-server service (what the server printed to its terminal).
    # ?lines=300 &q=text &format=text (download)
    . ([scriptblock]::Create($using:SysLoggingCode))
    $n = 300
    $v = 0
    if ($WebEvent.Query['lines'] -and [int]::TryParse([string]$WebEvent.Query['lines'], [ref]$v)) { $n = [math]::Min([math]::Max($v, 10), 20000) }
    $q = [string]$WebEvent.Query['q']
    if ($q.Length -gt 200) { $q = $q.Substring(0, 200) }
    $r = Read-WZJournal -Lines $n -Text $q.Trim()
    if ($WebEvent.Query['format'] -eq 'text') {
        if (-not $r.available) { Set-PodeResponseStatus -Code 404 -NoErrorPage; Write-PodeTextResponse -Value $r.reason; return }
        $name = 'wz-{0}-journal-{1:yyyyMMdd-HHmm}.log' -f [System.Environment]::MachineName, [datetime]::Now
        Set-PodeHeader -Name 'Content-Disposition' -Value "attachment; filename=`"$name`""
        Write-PodeTextResponse -Value (($r.lines -join "`n") + "`n") -ContentType 'text/plain'
        return
    }
    Write-PodeJsonResponse -Value @{ success = $true; available = $r.available; reason = $r.reason; unit = $r.unit; lines = $r.lines }
}
