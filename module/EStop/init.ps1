# EStop module init - loaded automatically by WZ-Server-Core.ps1
# The state is kept in ./data/estop-state.json as well as in Pode state, and that file is
# what counts at startup, so a restart never releases a stop (state.json may be older).
. ./module/EStop/EStop-Common.ps1

New-PodeLockable -Name 'EStopLock'
Initialize-ESKey
Set-PodeState -Name 'EStop' -Value (Read-ESState) | Out-Null
# What the software PLC last reported. Empty until it checks in.
Set-PodeState -Name 'EStopPlc' -Value @{ seen = 0; lite = $false; coils = @() } | Out-Null
# The button Pis, see EStop-Common.ps1
Set-PodeState -Name 'EStopDevices' -Value (Read-ESDevices) | Out-Null
