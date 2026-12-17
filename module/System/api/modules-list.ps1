{
    # Every module folder, whether it is on for the next start, and whether it loaded at this start.
    . ([scriptblock]::Create($using:SysModulesCode))
    $loaded = @($using:SysLoadedModules)
    $list = @(Get-WZModuleList | ForEach-Object {
        @{
            name           = $_.Name
            description    = $_.Description
            order          = $_.Order
            default        = $_.Default
            serverDisabled = $_.ServerDisabled
            override       = $_.Override
            enabled        = $_.Enabled
            loaded         = ($loaded -contains $_.Name)
            locked         = ($WZModuleLocked -contains $_.Name)
        }
    })
    $pending = @($list | Where-Object { $_.enabled -ne $_.loaded }).Count
    Write-PodeJsonResponse -Value @{ success = $true; modules = $list; restartNeeded = ($pending -gt 0) } -Depth 4
}
