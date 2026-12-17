# Module list helpers, shared by the auto-loader in WZ-Server-Core.ps1 and the
# Modules page (/system/modules, System module).
#
# Whether a module loads is decided in this order, last one wins:
#   1. "enabled" in module/<name>/module.json        (default true)
#   2. "disabledModules" in ./data/server.json       (turns a module off on this machine)
#   3. "modules" in ./data/modules.json              (written by the Modules page:
#                                                     { "modules": { "music": false, "GameTemplate": true } })
# Both data files are gitignored, so a pull or a branch switch never undoes a toggle.
# The files are read every time, so a reload in place (Restart-PodeServer) sees new values.

$WZModuleOverridePath = './data/modules.json'

# Modules that the Modules page will not turn off, because the page itself lives in them.
$WZModuleLocked = @('System')

function Get-WZModuleOverrides {
    $map = @{}
    if (Test-Path $WZModuleOverridePath) {
        try {
            $cfg = Get-Content $WZModuleOverridePath -Raw | ConvertFrom-Json
            if ($cfg.modules) {
                foreach ($p in $cfg.modules.PSObject.Properties) { $map[$p.Name] = [bool]$p.Value }
            }
        } catch { Write-Host "data/modules.json could not be read, ignoring it: $_" }
    }
    return $map
}

function Save-WZModuleOverrides([hashtable]$Map) {
    if (!(Test-Path ./data/)) { New-Item -ItemType Directory -Path ./data | Out-Null }
    $ordered = [ordered]@{}
    foreach ($k in ($Map.Keys | Sort-Object)) { $ordered[$k] = [bool]$Map[$k] }
    @{ modules = $ordered } | ConvertTo-Json -Depth 3 | Set-Content -Path $WZModuleOverridePath
}

# Every folder in ./module, sorted by load order then name, with:
#   Name, Path, Order, Description, Default (module.json), ServerDisabled (data/server.json),
#   Override ($true/$false/$null from data/modules.json), Base (without the override), Enabled.
function Get-WZModuleList {
    $serverDisabled = @()
    if (Test-Path './data/server.json') {
        try { $serverDisabled = @((Get-Content './data/server.json' -Raw | ConvertFrom-Json).disabledModules) } catch { }
    }
    $overrides = Get-WZModuleOverrides
    Get-ChildItem -Path './module' -Directory | ForEach-Object {
        $dir = $_
        $default = $true
        $order = 100
        $desc = ''
        $cfgPath = Join-Path $dir.FullName 'module.json'
        if (Test-Path $cfgPath) {
            try {
                $cfg = Get-Content $cfgPath -Raw | ConvertFrom-Json
                if ($null -ne $cfg.enabled)     { $default = [bool]$cfg.enabled }
                if ($null -ne $cfg.order)       { $order   = [int]$cfg.order }
                if ($null -ne $cfg.description) { $desc    = [string]$cfg.description }
            } catch { Write-Host "Module '$($dir.Name)': bad module.json, using defaults" }
        }
        $isServerOff = $serverDisabled -contains $dir.Name
        $base = $default -and -not $isServerOff
        $override = if ($overrides.ContainsKey($dir.Name)) { $overrides[$dir.Name] } else { $null }
        $enabled = if ($null -ne $override) { $override } else { $base }
        [pscustomobject]@{
            Name           = $dir.Name
            Path           = $dir.FullName
            Order          = $order
            Description    = $desc
            Default        = $default
            ServerDisabled = $isServerOff
            Override       = $override
            Base           = $base
            Enabled        = $enabled
        }
    } | Sort-Object Order, Name
}
