{
    . ./module/DMX/Dmx-Common.ps1
    $id = [string]$WebEvent.Data.id
    Invoke-DmxChange {
        param($config)
        if (-not ($config.scenes | Where-Object { $_.id -eq $id })) { throw 'That scene no longer exists' }
        $config.scenes = @($config.scenes | Where-Object { $_.id -ne $id })
        if ($config.settings.startScene -eq $id) { $config.settings.startScene = '' }
    }
}
