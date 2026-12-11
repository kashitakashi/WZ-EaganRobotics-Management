# Stacklight module init - loaded automatically by WZ-Server-Core.ps1
# Config.ps1 locks "StackConfigLock" and the FMS WebSocket client locks "StackConfig";
# neither lock was created anywhere before, so create them here.
if (-not (Test-PodeState -Name "StackConfig")) {
    Set-PodeState -Name "StackConfig" -Value @{} | Out-Null   # keep any value restored from state.json
}
New-PodeLockable -Name "StackConfigLock"
New-PodeLockable -Name "StackConfig"
New-PodeLockable -Name "StackState"   # locked by the FMS matchTime handler and Arena_stackForceUpdate.ps1
