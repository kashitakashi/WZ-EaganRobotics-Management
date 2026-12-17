# FreeKiosk module routes - loaded automatically by WZ-Server-Core.ps1
#
#   Pages : /kiosk               list, register, send a URL to every kiosk
#           /kiosk/:id           manage one kiosk
#   API   : GET  /api/kiosk/list
#           POST /api/kiosk/register        { id?, name, host, port, apiKey?, location? }  (id = update)
#           POST /api/kiosk/broadcast       { action, ... } to every kiosk
#           GET  /api/kiosk/:id/status
#           GET  /api/kiosk/:id/screenshot
#           POST /api/kiosk/:id/command     { action, ... }
#           POST /api/kiosk/:id/remove
#
# FreeKiosk REST API: https://github.com/RushB-fr/freekiosk/blob/main/docs/rest-api.md

Add-PodeRoute -Method Get -Path '/kiosk' -ScriptBlock { Write-PodeViewResponse -Path 'index' -Folder 'FreeKiosk' }

Add-PodeRoute -Method Get -Path '/kiosk/:id' -ScriptBlock {
    $id = [string]$WebEvent.Parameters['id']
    # Only an 8 character hex id is accepted. This also keeps the value safe
    # to print inside the page, since it is the only thing the view prints.
    if ($id -notmatch '^[a-f0-9]{8}$') {
        Set-PodeResponseStatus -Code 404 -Description 'Unknown kiosk'
        return
    }
    Write-PodeViewResponse -Path 'device' -Folder 'FreeKiosk' -Data @{ id = $id }
}

Add-PodeRouteGroup -Path '/api/kiosk' -Routes {
    Add-PodeRoute -Method Get  -Path '/list'            -FilePath './module/FreeKiosk/api/list.ps1'
    Add-PodeRoute -Method Post -Path '/register'        -FilePath './module/FreeKiosk/api/register.ps1'
    Add-PodeRoute -Method Post -Path '/broadcast'       -FilePath './module/FreeKiosk/api/broadcast.ps1'
    Add-PodeRoute -Method Get  -Path '/:id/status'      -FilePath './module/FreeKiosk/api/status.ps1'
    Add-PodeRoute -Method Get  -Path '/:id/screenshot'  -FilePath './module/FreeKiosk/api/screenshot.ps1'
    Add-PodeRoute -Method Post -Path '/:id/command'     -FilePath './module/FreeKiosk/api/command.ps1'
    Add-PodeRoute -Method Post -Path '/:id/remove'      -FilePath './module/FreeKiosk/api/remove.ps1'
}
