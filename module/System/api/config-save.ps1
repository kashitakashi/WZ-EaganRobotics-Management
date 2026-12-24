{
    # { confirm: "config", text: "<the whole server.json as JSON text>", check: true|false }
    # Checks the config, keeps a backup of the current file in data/config-backups, and saves it.
    # With check: true only the checks run and nothing is written.
    # A secret sent back as the mask (********) keeps its saved value.
    . ([scriptblock]::Create($using:SysCommonCode))
    . ([scriptblock]::Create($using:SysConfigCode))
    . ([scriptblock]::Create($using:SysModulesCode))
    if (-not (Test-SysConfirm 'config')) { return }

    $text = $WebEvent.Data.text
    if ($text -isnot [string]) {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = 'Send the config as text' }
        return
    }
    if ([Text.Encoding]::UTF8.GetByteCount($text) -gt $SysConfigMaxBytes) {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = "The config is larger than $($SysConfigMaxBytes / 1024) KB" }
        return
    }
    try { $new = ConvertFrom-SysConfigText $text }
    catch {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = $_.Exception.Message; errors = @(@{ key = ''; message = $_.Exception.Message }) } -Depth 4
        return
    }

    # One save at a time, so two pages never write over each other's backup.
    Enter-PodeLockable -Name 'SystemConfigLock' -Timeout 10000
    try {
        $old = $null
        try { $old = Read-SysConfig } catch { }
        $missing = Restore-SysConfigSecrets $new $old
        $check = Test-SysConfig $new @(Get-WZModuleList | ForEach-Object Name)
        $errors = [System.Collections.Generic.List[object]]::new()
        foreach ($m in $missing) { $errors.Add(@{ key = $m; message = "$m has no saved value to keep. Type the value instead of $SysConfigMask." }) }
        foreach ($e in $check.errors) { $errors.Add($e) }

        $atStart = $null
        if ($using:SysConfigAtStart) { $atStart = ConvertFrom-SysConfigText $using:SysConfigAtStart }
        $changed = @(Get-SysConfigPending $new $old) + @(
            $SysConfigFields | Where-Object { $_.applies -eq 'live' } | ForEach-Object {
                if ((Get-SysConfigValueText $new $_.key) -cne (Get-SysConfigValueText $old $_.key)) { $_.key }
            })

        $result = @{
            success  = ($errors.Count -eq 0)
            errors   = $errors.ToArray()
            warnings = $check.warnings
            changed  = @($changed)
        }
        if ($errors.Count -gt 0) {
            $result.error = 'Not saved: fix the settings marked below'
        } elseif ($WebEvent.Data.check -eq $true) {
            $result.checked = $true
        } elseif (@($changed).Count -eq 0) {
            $result.saved = $false
            $result.message = 'Nothing changed, so nothing was saved'
        } else {
            $result.backup = Save-SysConfig $new
            $result.saved = $true
            $result.message = 'Saved data/server.json'
        }
        # What waits for a restart: the new config once it is saved (or would be, for a check),
        # otherwise the file as it still is.
        $basis = if ($errors.Count -gt 0) { $old } else { $new }
        $pending = if ($basis) { Get-SysConfigPending $basis $atStart } else { @() }
        $result.pending = @($pending)
        $result.restartNeeded = (@($pending).Count -gt 0)
    }
    finally { Exit-PodeLockable -Name 'SystemConfigLock' }
    if ($result.saved) {
        try { Write-WZLog "data/server.json saved from the Server Config page (changed: $($result.changed -join ', '); backup: $($result.backup))" -Source 'system' } catch { }
    }
    $code = if ($result.success) { 200 } else { 400 }
    Write-PodeJsonResponse -StatusCode $code -Value $result -Depth 6
}
