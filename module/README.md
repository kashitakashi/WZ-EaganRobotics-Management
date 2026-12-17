# Modules

Every folder in `module/` is loaded automatically by `WZ-Server-Core.ps1` at startup.
You never need to edit `server.ps1` or `WZ-Server-Core.ps1` to add a module.

## Folder layout

```
module/
  MyModule/
    module.json   optional - enable/disable and load order
    init.ps1      optional - Pode state and lockables
    routes.ps1    optional - Add-PodeRoute / Add-PodeRouteGroup calls
    api/          your route scriptblock files (folder can be in any name)
```

## Load order

1. All modules' `init.ps1` run first, then all modules' `routes.ps1`,
   so a module's routes can use state created by another module.
2. Modules load by `order` in `module.json` (lowest first, default 100), then by folder name.

Current modules: arena (10), Game2026 (20), Stacklight (30), music (40), StationDisplay (50), FreeKiosk (60), System (90).

`GameTemplate` is disabled on purpose: it is the starting point for next season's game module.
See `module/GameTemplate/README.md`.

## module.json

```json
{
    "enabled": true,
    "order": 50,
    "description": "What this module does"
}
```

Set `"enabled": false` to skip a module without deleting it.
To skip modules on one machine only, add them to `data/server.json`:

```json
"disabledModules": ["music", "Stacklight"]
```

Or use the **Modules** page (System menu, `/system/modules`): each module has an on/off switch.
Choices are saved in `data/modules.json` (gitignored) and win over `module.json` and
`disabledModules`. A change takes effect at the next restart; the page shows a Restart button
when a module's switch does not match what is loaded. `System` cannot be turned off there.
The rules are in `WZ-Modules.ps1`, used by both the loader and the page.

Menu links and home page tiles carry `data-module="<name>"` (space-separated when a page needs
more than one module, e.g. `data-module="arena Game2026"`). When a module is off, its links are
hidden, and a menu or home section with nothing left in it is hidden too. Give the links of a
new module the same attribute.

## init.ps1

Runs after `Restore-PodeState`, so do not overwrite saved state unless you mean to:

```powershell
if (-not (Test-PodeState -Name "MyState")) {
    Set-PodeState -Name "MyState" -Value @{ count = 0 } | Out-Null
}
New-PodeLockable -Name "MyStateLock"
```

## routes.ps1

Use full URL paths. Several modules can share the same group path (for example `/api/arena`).
`-FilePath` is relative to the server root.

```powershell
Add-PodeRoute -Method Get -Path "/mymodule" -ScriptBlock { Write-PodeViewResponse -Path "mymodule/index" }

Add-PodeRouteGroup -Path "/api/mymodule" -Routes {
    Add-PodeRoute -Method Get,Post -Path "/status" -FilePath "./module/MyModule/api/status.ps1"
}
```

`routes.ps1` runs inside the server script block, so `$serverSettings`, `$podeServer` and
`$FMSAddress` are available, e.g. `if ($serverSettings.Music) { ... }`.
Variables set in `routes.ps1` can be read in route files with `$using:VarName`.

If a module's `init.ps1` or `routes.ps1` throws, the error is logged and the server keeps starting.
