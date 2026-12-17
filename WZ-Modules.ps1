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

# ---- Menu ------------------------------------------------------------------------------
# Each module keeps the pages it shows in module/<name>/menu/ (served as the Pode view
# folder <name>, so routes use Write-PodeViewResponse -Path 'page' -Folder '<name>'), and
# lists its menu links in module/<name>/menu/menu.json:
#   { "items": [ { "section": "Match", "label": "Scorekeeper", "href": "/arena/scorekeeper",
#                  "description": "...", "order": 10, "homeLabel": "...", "tile": "display",
#                  "newTab": false, "nav": true, "home": true, "requires": ["Game2026"] } ] }
# Only loaded modules add links, so a module that is off takes its menu entries with it.
# "requires" hides a link unless those modules loaded too. nav/home pick the top menu and
# the home page tiles (both default true). tile is "display" or "tool" for the tile colour.

# Menu sections in display order. A section a module names that is not here goes at the end.
$WZMenuSections = @(
    @{ name = 'Match' }
    @{ name = 'Field' }
    @{ name = 'Audio' }
    @{ name = 'Displays'; home = 'Displays (open full screen)' }
    @{ name = 'Station signs'; home = 'Station signs (one screen per driver station, add ?small=1 for number only)'; id = 'stations' }
    @{ name = 'System' }
)

# Links that belong to the core server rather than a module.
$WZCoreMenu = @(
    [pscustomobject]@{ section = 'System'; order = 20; label = 'Nexus'; href = '/nexus'; tile = 'tool'; description = 'Nexus API key and event key' }
)

# Menu items of the loaded modules (and the core), each with a module name.
function Get-WZMenuItems([object[]]$Modules) {
    $loaded = @($Modules | ForEach-Object { $_.Name })
    $items = [System.Collections.Generic.List[object]]::new()
    foreach ($i in $WZCoreMenu) { $items.Add(($i | Select-Object *, @{ n = 'module'; e = { '' } })) }
    foreach ($m in $Modules) {
        $file = Join-Path $m.Path 'menu/menu.json'
        if (-not (Test-Path $file)) { continue }
        try { $cfg = Get-Content $file -Raw | ConvertFrom-Json }
        catch { Write-Host "Module '$($m.Name)': bad menu/menu.json, no menu links"; continue }
        foreach ($i in @($cfg.items)) {
            if (-not $i.label -or -not $i.href) { continue }
            $missing = @($i.requires | Where-Object { $_ -and ($loaded -notcontains $_) })
            if ($missing.Count) { continue }
            $items.Add(($i | Select-Object *, @{ n = 'module'; e = { $m.Name } }))
        }
    }
    return $items
}

function Get-WZMenuSectionNames([object[]]$Items) {
    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($s in $WZMenuSections) { $names.Add($s.name) }
    foreach ($i in $Items) { if ($i.section -and -not $names.Contains([string]$i.section)) { $names.Add([string]$i.section) } }
    return $names
}

function Get-WZSortedItems([object[]]$Items, [string]$Section) {
    return @($Items | Where-Object { [string]$_.section -eq $Section } |
        Sort-Object @{ e = { if ($null -ne $_.order) { [int]$_.order } else { 100 } } }, label)
}

function ConvertTo-WZHtml([string]$Text) { return [System.Net.WebUtility]::HtmlEncode($Text) }

# The dropdown sections of the top menu (views/shared/nav.pode).
function ConvertTo-WZNavHtml([object[]]$Items) {
    $sb = [System.Text.StringBuilder]::new()
    foreach ($section in Get-WZMenuSectionNames $Items) {
        $links = @(Get-WZSortedItems ($Items | Where-Object { $_.nav -ne $false }) $section)
        if (-not $links.Count) { continue }
        [void]$sb.AppendLine('        <div class="menu-group">')
        [void]$sb.AppendLine('            <button type="button" class="menu-label" aria-expanded="false">' + (ConvertTo-WZHtml $section) + '</button>')
        [void]$sb.AppendLine('            <div class="menu-panel">')
        foreach ($l in $links) {
            $target = if ($l.newTab) { ' target="_blank"' } else { '' }
            [void]$sb.AppendLine('                <a href="' + (ConvertTo-WZHtml $l.href) + '"' + $target + ' data-module="' + (ConvertTo-WZHtml $l.module) + '">' + (ConvertTo-WZHtml $l.label) + '</a>')
        }
        [void]$sb.AppendLine('            </div>')
        [void]$sb.AppendLine('        </div>')
    }
    return $sb.ToString()
}

# The tile sections of the home page (views/index.pode).
function ConvertTo-WZHomeHtml([object[]]$Items) {
    $sb = [System.Text.StringBuilder]::new()
    foreach ($section in Get-WZMenuSectionNames $Items) {
        $tiles = @(Get-WZSortedItems ($Items | Where-Object { $_.home -ne $false }) $section)
        if (-not $tiles.Count) { continue }
        $def = $WZMenuSections | Where-Object { $_.name -eq $section } | Select-Object -First 1
        $title = if ($def -and $def.home) { $def.home } else { $section }
        $id = if ($def -and $def.id) { ' id="' + $def.id + '"' } else { '' }
        [void]$sb.AppendLine('    <section class="tile-section"' + $id + '>')
        [void]$sb.AppendLine('        <h3>' + (ConvertTo-WZHtml $title) + '</h3>')
        [void]$sb.AppendLine('        <div class="tiles">')
        foreach ($t in $tiles) {
            $cls = if ($t.tile -in @('display', 'tool')) { 'tile ' + $t.tile } else { 'tile' }
            $target = if ($t.newTab) { ' target="_blank"' } else { '' }
            $label = if ($t.homeLabel) { $t.homeLabel } else { $t.label }
            [void]$sb.AppendLine('            <a class="' + $cls + '" href="' + (ConvertTo-WZHtml $t.href) + '"' + $target + ' data-module="' + (ConvertTo-WZHtml $t.module) + '"><strong>' + (ConvertTo-WZHtml $label) + '</strong><small>' + (ConvertTo-WZHtml $t.description) + '</small></a>')
        }
        [void]$sb.AppendLine('        </div>')
        [void]$sb.AppendLine('    </section>')
    }
    return $sb.ToString()
}
