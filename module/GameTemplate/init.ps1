# GameTemplate init - Pode state and lockables for the game.
# Loaded by WZ-Server-Core.ps1 (pass 1) only when module.json has "enabled": true.
#
# State and lock names start with the folder name, so this template can never
# overwrite Game2026's "points" / "StackState" even if both were enabled.
# When this module REPLACES Game2026, see README.md for the names other
# modules still read (for example the arena module reads "points").

$GameModule    = Split-Path $PSScriptRoot -Leaf
$GameModuleDir = "./module/$GameModule"
. (Join-Path $GameModuleDir 'Game-Common.ps1')

$gameCfg = Get-GameConfig -Dir $GameModuleDir

# Scores start at zero on every server start (same as Game2026). To keep scores
# across a restart instead, wrap this in: if (-not (Test-PodeState -Name ...)) { }
Set-PodeState -Name "$($GameModule)Points" -Value (New-GamePoints -Scoring $gameCfg.Scoring) | Out-Null
New-PodeLockable -Name "$($GameModule)Lock"
