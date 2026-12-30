# FieldPi module routes - loaded automatically by WZ-Server-Core.ps1
#
#   Page : /fieldpi
#   API  : GET  /api/fieldpi/list
#          GET  /api/fieldpi/install        state of the newest install over SSH
#          GET  /api/fieldpi/:id/pins       pins, choices and services, from the Pi
#          POST /api/fieldpi/register       { name, host, port, key }          needs X-EStop-Key
#                                          or { ..., user, password } to read the key over SSH
#          POST /api/fieldpi/:id/remove                                        needs X-EStop-Key
#          POST /api/fieldpi/:id/pins       { rev, pins, settings, force }     needs X-EStop-Key
#          POST /api/fieldpi/:id/restart    { service, force }                 needs X-EStop-Key

Add-PodeRoute -Method Get -Path '/fieldpi' -ScriptBlock { Write-PodeViewResponse -Path 'index' -Folder 'FieldPi' }

Add-PodeRouteGroup -Path '/api/fieldpi' -Routes {
    Add-PodeRoute -Method Get  -Path '/list'         -FilePath './module/FieldPi/api/list.ps1'
    Add-PodeRoute -Method Get  -Path '/install'      -FilePath './module/FieldPi/api/install.ps1'
    Add-PodeRoute -Method Post -Path '/register'     -FilePath './module/FieldPi/api/register.ps1'
    Add-PodeRoute -Method Post -Path '/:id/remove'   -FilePath './module/FieldPi/api/remove.ps1'
    Add-PodeRoute -Method Get  -Path '/:id/pins'     -FilePath './module/FieldPi/api/pins-get.ps1'
    Add-PodeRoute -Method Post -Path '/:id/pins'     -FilePath './module/FieldPi/api/pins-set.ps1'
    Add-PodeRoute -Method Post -Path '/:id/restart'  -FilePath './module/FieldPi/api/restart.ps1'
}
