# FreeKiosk module init - loaded automatically by WZ-Server-Core.ps1
# Kiosks are stored in ./data/freekiosk.json (see FreeKiosk-Common.ps1), not in Pode state,
# so API keys never end up in state.json. This lock guards writes to that file.
New-PodeLockable -Name "FreeKioskLock"
