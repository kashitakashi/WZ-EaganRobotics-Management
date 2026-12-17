# System module routes - loaded automatically by WZ-Server-Core.ps1
#
#   Page : /system                      server admin page
#          /system/config               view and edit data/server.json
#          /system/modules              turn modules on or off (takes effect after a restart)
#          /system/logs                 server logs: view, filter, download, systemd journal
#   API  : GET  /api/system/info        process id, uptime, versions, restart mode
#          GET  /api/system/config      data/server.json (secrets masked), field help, restart needed
#          POST /api/system/config      { confirm: "config", text, check }  check, back up and save it
#          GET  /api/system/config/backup ?name=  one backup from data/config-backups (secrets masked)
#          GET  /api/system/git/status  branch, commit, upstream, ahead/behind, changes, branches
#          GET  /api/system/git/log     last 20 commits
#          POST /api/system/git/fetch   git fetch --all --prune
#          POST /api/system/git/pull    { confirm: "pull" }            git pull --ff-only
#          POST /api/system/git/switch  { confirm: "switch", branch }  git switch <known branch>
#          POST /api/system/git/source  { confirm: "source", id }      add a source from sources.json as a remote, fetch it
#          POST /api/system/restart     { confirm: "restart" }
#          POST /api/system/shutdown    { confirm: "shutdown" }
#          GET  /api/system/modules     every module: description, order, on at next start, loaded now
#          POST /api/system/modules     { confirm: "modules", name, enabled }  write data/modules.json
#          GET  /api/system/service     systemd service: installed, enabled, running
#          POST /api/system/service/install { confirm: "service" }  write the unit, enable it, and
#                                       hand this server over to the service
#          POST /api/system/service/enable    { confirm: "service-enable" }    start at boot
#          POST /api/system/service/disable   { confirm: "service-disable" }   don't start at boot
#          POST /api/system/service/uninstall { confirm: "service-uninstall" } disable, delete the unit
#          GET  /api/system/logs        log entries, newest first: ?log=&level=&hours=&q=&limit=
#          GET  /api/system/logs/download   the same as a text file
#          GET  /api/system/logs/journal    systemd journal of wz-server: ?lines=&q=&format=text
#          GET  /api/system/logs/settings   log files, days kept, web request logging on/off
#          POST /api/system/logs/requests   { minutes }  log every web request for a while (0 = off)
#
# Log text shown by the page or downloaded has the Beefweb password and kiosk API keys masked.
#
# Only the fixed git commands in System-Common.ps1 can run. Nothing the browser sends is
# passed to git except a branch name, and only when it exactly matches an existing branch.

# The helpers are read once here and handed to each route with $using, so the routes keep
# working after a pull or branch switch changes (or removes) the files on disk.
$SysCommonCode = Get-Content -Path './module/System/System-Common.ps1' -Raw
# Code sources (GitHub repos) the page offers, e.g. the kashitakashi fork and the Test2220 repo.
$SysSourcesJson = Get-Content -Path './module/System/sources.json' -Raw
# systemd unit template for Install service.
$SysServiceTemplate = if (Test-Path './deploy/systemd/wz-server.service') { Get-Content -Path './deploy/systemd/wz-server.service' -Raw } else { '' }

# Module list rules (shared with the loader) and the modules that loaded at this start.
$SysModulesCode = Get-Content -Path './WZ-Modules.ps1' -Raw
# Log reading and masking rules (shared with the logging set up in WZ-Server-Core.ps1).
$SysLoggingCode = Get-Content -Path './WZ-Logging.ps1' -Raw
$SysLoadedModules = @($wzModules | ForEach-Object { $_.Name })
# Server Config page rules, and data/server.json as it was when this start read it, to tell
# which saved settings still wait for a restart.
$SysConfigCode = Get-Content -Path './module/System/System-Config.ps1' -Raw
$SysConfigAtStart = if (Test-Path './data/server.json') { Get-Content -Path './data/server.json' -Raw } else { '' }
# New on every start, including a reload in place (same PID), so pages can tell the restart finished.
$SysBootId = [guid]::NewGuid().ToString()

Add-PodeRoute -Method Get -Path '/system' -ScriptBlock { Write-PodeViewResponse -Path 'index' -Folder 'System' }
Add-PodeRoute -Method Get -Path '/system/config' -ScriptBlock { Write-PodeViewResponse -Path 'config' -Folder 'System' }
Add-PodeRoute -Method Get -Path '/system/modules' -ScriptBlock { Write-PodeViewResponse -Path 'modules' -Folder 'System' }
Add-PodeRoute -Method Get -Path '/system/logs' -ScriptBlock { Write-PodeViewResponse -Path 'logs' -Folder 'System' }

Add-PodeRouteGroup -Path '/api/system' -Routes {
    Add-PodeRoute -Method Get  -Path '/info'       -FilePath './module/System/api/info.ps1'
    Add-PodeRoute -Method Get  -Path '/config'        -FilePath './module/System/api/config-get.ps1'
    Add-PodeRoute -Method Post -Path '/config'        -FilePath './module/System/api/config-save.ps1'
    Add-PodeRoute -Method Get  -Path '/config/backup' -FilePath './module/System/api/config-backup.ps1'
    Add-PodeRoute -Method Get  -Path '/git/status' -FilePath './module/System/api/git-status.ps1'
    Add-PodeRoute -Method Get  -Path '/git/log'    -FilePath './module/System/api/git-log.ps1'
    Add-PodeRoute -Method Post -Path '/git/fetch'  -FilePath './module/System/api/git-fetch.ps1'
    Add-PodeRoute -Method Post -Path '/git/pull'   -FilePath './module/System/api/git-pull.ps1'
    Add-PodeRoute -Method Post -Path '/git/switch' -FilePath './module/System/api/git-switch.ps1'
    Add-PodeRoute -Method Post -Path '/git/source' -FilePath './module/System/api/git-source.ps1'
    Add-PodeRoute -Method Post -Path '/restart'    -FilePath './module/System/api/restart.ps1'
    Add-PodeRoute -Method Post -Path '/shutdown'   -FilePath './module/System/api/shutdown.ps1'
    Add-PodeRoute -Method Get  -Path '/modules'    -FilePath './module/System/api/modules-list.ps1'
    Add-PodeRoute -Method Post -Path '/modules'    -FilePath './module/System/api/modules-set.ps1'
    Add-PodeRoute -Method Get  -Path '/service'    -FilePath './module/System/api/service-status.ps1'
    Add-PodeRoute -Method Post -Path '/service/install' -FilePath './module/System/api/service-install.ps1'
    Add-PodeRoute -Method Post -Path '/service/enable'  -FilePath './module/System/api/service-enable.ps1'
    Add-PodeRoute -Method Post -Path '/service/disable' -FilePath './module/System/api/service-disable.ps1'
    Add-PodeRoute -Method Post -Path '/service/uninstall' -FilePath './module/System/api/service-uninstall.ps1'
    Add-PodeRoute -Method Get  -Path '/logs'          -FilePath './module/System/api/logs-read.ps1'
    Add-PodeRoute -Method Get  -Path '/logs/download' -FilePath './module/System/api/logs-download.ps1'
    Add-PodeRoute -Method Get  -Path '/logs/journal'  -FilePath './module/System/api/logs-journal.ps1'
    Add-PodeRoute -Method Get  -Path '/logs/settings' -FilePath './module/System/api/logs-settings.ps1'
    Add-PodeRoute -Method Post -Path '/logs/requests' -FilePath './module/System/api/logs-requests.ps1'
}
