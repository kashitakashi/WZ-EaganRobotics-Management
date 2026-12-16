# System module routes - loaded automatically by WZ-Server-Core.ps1
#
#   Page : /system                      server admin page
#   API  : GET  /api/system/info        process id, uptime, versions, restart mode
#          GET  /api/system/git/status  branch, commit, upstream, ahead/behind, changes, branches
#          GET  /api/system/git/log     last 20 commits
#          POST /api/system/git/fetch   git fetch --all --prune
#          POST /api/system/git/pull    { confirm: "pull" }            git pull --ff-only
#          POST /api/system/git/switch  { confirm: "switch", branch }  git switch <known branch>
#          POST /api/system/restart     { confirm: "restart" }
#          POST /api/system/shutdown    { confirm: "shutdown" }
#
# Only the fixed git commands in System-Common.ps1 can run. Nothing the browser sends is
# passed to git except a branch name, and only when it exactly matches an existing branch.

# The helpers are read once here and handed to each route with $using, so the routes keep
# working after a pull or branch switch changes (or removes) the files on disk.
$SysCommonCode = Get-Content -Path './module/System/System-Common.ps1' -Raw

Add-PodeRoute -Method Get -Path '/system' -ScriptBlock { Write-PodeViewResponse -Path 'system/index' }

Add-PodeRouteGroup -Path '/api/system' -Routes {
    Add-PodeRoute -Method Get  -Path '/info'       -FilePath './module/System/api/info.ps1'
    Add-PodeRoute -Method Get  -Path '/git/status' -FilePath './module/System/api/git-status.ps1'
    Add-PodeRoute -Method Get  -Path '/git/log'    -FilePath './module/System/api/git-log.ps1'
    Add-PodeRoute -Method Post -Path '/git/fetch'  -FilePath './module/System/api/git-fetch.ps1'
    Add-PodeRoute -Method Post -Path '/git/pull'   -FilePath './module/System/api/git-pull.ps1'
    Add-PodeRoute -Method Post -Path '/git/switch' -FilePath './module/System/api/git-switch.ps1'
    Add-PodeRoute -Method Post -Path '/restart'    -FilePath './module/System/api/restart.ps1'
    Add-PodeRoute -Method Post -Path '/shutdown'   -FilePath './module/System/api/shutdown.ps1'
}
