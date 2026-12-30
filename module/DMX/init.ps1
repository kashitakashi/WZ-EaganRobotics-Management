# DMX module init - loaded automatically by WZ-Server-Core.ps1
# Settings, fixtures and scenes are in ./data/dmx.json (see Dmx-Common.ps1). Live levels are
# held by the engine (DmxEngine.cs), not in Pode state.
New-PodeLockable -Name 'DmxLock'

. ./module/DMX/Dmx-Common.ps1

# A reload in place keeps the process, so the engine may be compiled and running already.
$dmxFirstStart = -not ('WzDmxEngine' -as [type])
if ($dmxFirstStart) { Add-Type -Path './module/DMX/DmxEngine.cs' }

$dmxConfig = Get-DmxConfig
Set-DmxEngine -Config $dmxConfig
if ($dmxFirstStart -and $dmxConfig.settings.startScene) {
    $dmxScene = $dmxConfig.scenes | Where-Object { $_.id -eq $dmxConfig.settings.startScene } | Select-Object -First 1
    if ($dmxScene) { Invoke-DmxScene -Config $dmxConfig -Scene $dmxScene -FadeMs 0 }
}
[WzDmxEngine]::Start()

# Stops sending when the server stops, or before a reload in place, which may be turning this
# module off. The event must be Restarting: Restart fires after the reload and would stop the
# engine that was just started. Older Pode versions do not have it, and then sending carries on.
Register-PodeEvent -Type Terminate -Name 'DmxStop' -ScriptBlock { [WzDmxEngine]::Stop() }
try { Register-PodeEvent -Type Restarting -Name 'DmxStopReload' -ScriptBlock { [WzDmxEngine]::Stop() } } catch { }

# Network errors go to the server log once, when they start and when they clear.
Add-PodeTimer -Name 'DmxWatch' -Interval 5 -ScriptBlock {
    $now = [WzDmxEngine]::Error
    $before = [string](Get-PodeState -Name 'DmxLastError')
    if ($now -ne $before) {
        Set-PodeState -Name 'DmxLastError' -Value $now | Out-Null
        if ($now) { Write-WZLog "Cannot send to the DMX node: $now" -Level Warning -Source 'dmx' }
        else { Write-WZLog 'Sending to the DMX node again' -Source 'dmx' }
    }
}
