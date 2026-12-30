# EStop module routes - loaded automatically by WZ-Server-Core.ps1
#
#   Page : /arena/estop
#   API  : GET  /api/arena/estop        the state, open to displays
#          POST /api/arena/estop        { target, type, action }      needs X-EStop-Key
#          POST /api/arena/estop/plc    used by soft-plc.ps1          needs X-EStop-Key

Add-PodeRoute -Method Get -Path '/arena/estop' -ScriptBlock { Write-PodeViewResponse -Path 'index' -Folder 'EStop' }

Add-PodeRoute -Method Get  -Path '/api/arena/estop'     -FilePath './module/EStop/api/state.ps1'
Add-PodeRoute -Method Post -Path '/api/arena/estop'     -FilePath './module/EStop/api/change.ps1'
Add-PodeRoute -Method Post -Path '/api/arena/estop/plc' -FilePath './module/EStop/api/plc.ps1'
