{
    # { confirm: "modules", name: "<module folder>", enabled: true|false }
    # Saves the choice in data/modules.json. The module loads or unloads at the next restart.
    . ([scriptblock]::Create($using:SysCommonCode))
    . ([scriptblock]::Create($using:SysModulesCode))
    if (-not (Test-SysConfirm 'modules')) { return }

    $name = [string]$WebEvent.Data.name
    $want = $WebEvent.Data.enabled
    if ($want -isnot [bool]) {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = 'enabled must be true or false' }
        return
    }
    # Only an existing module folder name, matched exactly, is accepted.
    $mod = Get-WZModuleList | Where-Object { $_.Name -ceq $name } | Select-Object -First 1
    if (-not $mod) {
        Write-PodeJsonResponse -StatusCode 404 -Value @{ success = $false; error = "No module named '$name'" }
        return
    }
    if (-not $want -and ($WZModuleLocked -contains $mod.Name)) {
        Write-PodeJsonResponse -StatusCode 400 -Value @{ success = $false; error = "$($mod.Name) runs this page and cannot be turned off here" }
        return
    }

    Lock-PodeObject -Name 'SystemModulesLock' -ScriptBlock {
        $map = Get-WZModuleOverrides
        # Keep the file small: drop the entry when it matches what module.json and server.json say anyway.
        if ($want -eq $mod.Base) { $map.Remove($mod.Name) } else { $map[$mod.Name] = $want }
        Save-WZModuleOverrides $map
    }

    $loaded = @($using:SysLoadedModules) -contains $mod.Name
    Write-PodeJsonResponse -Value @{
        success       = $true
        name          = $mod.Name
        enabled       = $want
        loaded        = $loaded
        restartNeeded = ($want -ne $loaded)
    }
}
