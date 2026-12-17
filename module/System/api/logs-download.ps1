{
    # The same entries as /api/system/logs, as a text file (oldest first), secrets masked.
    . ([scriptblock]::Create($using:SysLoggingCode))
    $a = Get-WZLogQuery $WebEvent.Query -MaxLimit 50000
    if (-not $WebEvent.Query['limit']) { $a.Limit = 50000 }
    $r = Read-WZLogEntries @a
    $which = if ($a.Logs.Count -eq 1) { $a.Logs[0] } else { 'all' }
    $name = 'wz-{0}-{1}-{2:yyyyMMdd-HHmm}.log' -f [System.Environment]::MachineName, $which, [datetime]::Now
    $head = "# WZ server logs from $([System.Environment]::MachineName), $([datetime]::Now.ToString('yyyy-MM-dd HH:mm:ss zzz'))`n" +
            "# log=$which level=$($a.Level) hours=$($a.Hours) search='$($a.Text)' entries=$($r.entries.Count)$(if ($r.truncated) { ' (oldest left out)' })`n" +
            "# Passwords and API keys are masked.`n"
    Set-PodeHeader -Name 'Content-Disposition' -Value "attachment; filename=`"$name`""
    Write-PodeTextResponse -Value ($head + (ConvertTo-WZLogText $r.entries)) -ContentType 'text/plain'
}
