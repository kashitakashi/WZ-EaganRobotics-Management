# GameTemplate routes - loaded by WZ-Server-Core.ps1 (pass 2) only when enabled.
#
#   Page : /game/scorekeeper           generic scorekeeper built from config/scoring.json
#   API  : GET      /api/game/config        scoring.json + gametiming.json (the page reads this)
#          GET      /api/game/score         totals and per-element breakdown for both alliances
#          GET      /api/game/period        current period (auto, pause, tele, end, test, nonops)
#          GET,POST /api/game/scorekeeper   GET = raw counters, POST = change one counter:
#                                           { alliance: "red", element: "telePiece", value: 3 }
#                                           { alliance: "blue", element: "minorFoul", delta: 1 }
#          POST     /api/game/points/:alliance/:score   add counted points (field sensor / script)
#          GET,POST /api/game/reset         zero every counter
#
# Paths are /api/game/... so this template never clashes with Game2026's
# /api/arena/score, /api/arena/scorekeeper, /api/arena/points, ... routes.
# When a copy of this module REPLACES Game2026, see README.md
# ("Taking over from Game2026") for the pages that call the old paths.

# Folder name, so a copy at module/Game2027 needs no path edits.
# Route files read these with $using:GameModule / $using:GameModuleDir.
$GameModule    = Split-Path $PSScriptRoot -Leaf
$GameModuleDir = "./module/$GameModule"

Add-PodeRoute -Method Get -Path '/game/scorekeeper' -ScriptBlock {
    $gameModule = $using:GameModule
    Write-PodeViewResponse -Path 'scorekeeper' -Folder $gameModule -Data @{ Title = "$gameModule scorekeeper" }
}

Add-PodeRouteGroup -Path '/api/game' -Routes {
    Add-PodeRoute -Method Get       -Path '/config'          -FilePath "$GameModuleDir/api/config.ps1"
    Add-PodeRoute -Method Get       -Path '/score'           -FilePath "$GameModuleDir/api/score.ps1"
    Add-PodeRoute -Method Get       -Path '/period'          -FilePath "$GameModuleDir/api/period.ps1"
    Add-PodeRoute -Method Get, Post -Path '/scorekeeper'     -FilePath "$GameModuleDir/api/scorekeeper.ps1"
    Add-PodeRoute -Method Post      -Path '/points/:alliance/:score' -FilePath "$GameModuleDir/api/points.ps1"
    Add-PodeRoute -Method Get, Post -Path '/reset'           -FilePath "$GameModuleDir/api/reset.ps1"
}

# CHANGE ME: game specific stack light / field element routes go here.
# Game2026 example: /api/arena/Stack/state and /api/arena/Stack/update
# (module/Game2026/routes/API/Arena_stackForceUpdate.ps1) drove the hub lights per shift.
