{
    # Log entries for the Server Logs page, newest first, secrets masked.
    # ?log=all|server|errors|requests &level=Info &hours=24 &q=text &limit=500
    . ([scriptblock]::Create($using:SysLoggingCode))
    $a = Get-WZLogQuery $WebEvent.Query -MaxLimit 2000
    $r = Read-WZLogEntries @a
    Write-PodeJsonResponse -Depth 4 -Value @{
        success   = $true
        entries   = $r.entries
        truncated = $r.truncated
        matched   = $r.matched
        scanned   = $r.scanned
        now       = [datetime]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz')
    }
}
