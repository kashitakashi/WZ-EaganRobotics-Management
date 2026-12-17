{
    # data/server.json with secrets masked, what each setting means, and which saved changes
    # are still waiting for a restart.
    . ([scriptblock]::Create($using:SysConfigCode))
    . ([scriptblock]::Create($using:SysModulesCode))
    try { $cfg = Read-SysConfig }
    catch {
        # Still show the file, so a hand edit that broke it can be fixed from the page.
        $raw = Get-Content -Path $SysConfigPath -Raw
        Write-PodeJsonResponse -Value @{
            success = $true; broken = $true; error = "data/server.json cannot be read: $($_.Exception.Message)"
            text = $raw; fields = $SysConfigFields; modules = @(Get-WZModuleList | ForEach-Object Name)
            backups = (Get-SysConfigBackups); restartNeeded = $false; pending = @(); secrets = @()
        } -Depth 6
        return
    }
    if ($null -eq $cfg) { $cfg = [ordered]@{} }
    $found = [System.Collections.Generic.List[string]]::new()
    $masked = Protect-SysConfig $cfg '' $found
    $atStart = $null
    if ($using:SysConfigAtStart) { $atStart = ConvertFrom-SysConfigText $using:SysConfigAtStart }
    $pending = Get-SysConfigPending $cfg $atStart
    Write-PodeJsonResponse -Value @{
        success       = $true
        text          = (ConvertTo-SysConfigText $masked)
        fields        = $SysConfigFields
        modules       = @(Get-WZModuleList | ForEach-Object Name)
        secrets       = @($found)
        mask          = $SysConfigMask
        backups       = (Get-SysConfigBackups)
        pending       = @($pending)
        restartNeeded = (@($pending).Count -gt 0)
    } -Depth 6
}
