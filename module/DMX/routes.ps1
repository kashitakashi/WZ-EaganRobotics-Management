# DMX module routes - loaded automatically by WZ-Server-Core.ps1
#
#   Page : /dmx
#   API  : GET  /api/dmx/state
#          POST /api/dmx/settings         { enabled, protocol, address, startUniverse, priority, startScene }
#          POST /api/dmx/find             look for Art-Net nodes; they show up in state.nodes
#          POST /api/dmx/fixture          { id?, name, output, address, channels }   (id = update)
#          POST /api/dmx/fixture/remove   { id }
#          POST /api/dmx/levels           { fixtures: [ { id, levels: [0-255] } ], fade? }
#          POST /api/dmx/master           { master?: 0-100, blackout?: true|false }
#          POST /api/dmx/scene            { id?, name, fade }   saves the current look (id = overwrite)
#          POST /api/dmx/scene/recall     { id | name, fade? }
#          POST /api/dmx/scene/remove     { id }

Add-PodeRoute -Method Get -Path '/dmx' -ScriptBlock { Write-PodeViewResponse -Path 'index' -Folder 'DMX' }

Add-PodeRouteGroup -Path '/api/dmx' -Routes {
    Add-PodeRoute -Method Get  -Path '/state'          -FilePath './module/DMX/api/state.ps1'
    Add-PodeRoute -Method Post -Path '/settings'       -FilePath './module/DMX/api/settings.ps1'
    Add-PodeRoute -Method Post -Path '/find'           -FilePath './module/DMX/api/find.ps1'
    Add-PodeRoute -Method Post -Path '/fixture'        -FilePath './module/DMX/api/fixture.ps1'
    Add-PodeRoute -Method Post -Path '/fixture/remove' -FilePath './module/DMX/api/fixture-remove.ps1'
    Add-PodeRoute -Method Post -Path '/levels'         -FilePath './module/DMX/api/levels.ps1'
    Add-PodeRoute -Method Post -Path '/master'         -FilePath './module/DMX/api/master.ps1'
    Add-PodeRoute -Method Post -Path '/scene'          -FilePath './module/DMX/api/scene.ps1'
    Add-PodeRoute -Method Post -Path '/scene/recall'   -FilePath './module/DMX/api/scene-recall.ps1'
    Add-PodeRoute -Method Post -Path '/scene/remove'   -FilePath './module/DMX/api/scene-remove.ps1'
}
