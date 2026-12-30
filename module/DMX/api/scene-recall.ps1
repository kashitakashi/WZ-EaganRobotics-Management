{
    . ./module/DMX/Dmx-Common.ps1
    $d = $WebEvent.Data
    Invoke-DmxChange -NoSave {
        param($config)
        $scene = $config.scenes | Where-Object { ($d.id -and $_.id -eq [string]$d.id) -or (-not $d.id -and $_.name -eq [string]$d.name) } | Select-Object -First 1
        if (-not $scene) { throw 'There is no such scene' }
        $fade = if ([string]$d.fade -ne '') { $d.fade } else { $scene.fade }
        Invoke-DmxScene -Config $config -Scene $scene -FadeMs (Get-DmxFadeMs $fade)
        return @{ id = $scene.id; name = $scene.name }
    }
}
