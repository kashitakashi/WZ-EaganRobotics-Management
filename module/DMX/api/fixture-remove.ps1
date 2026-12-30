{
    . ./module/DMX/Dmx-Common.ps1
    $id = [string]$WebEvent.Data.id
    Invoke-DmxChange {
        param($config)
        if (-not ($config.fixtures | Where-Object { $_.id -eq $id })) { throw 'That fixture no longer exists' }
        $config.fixtures = @($config.fixtures | Where-Object { $_.id -ne $id })
        foreach ($sc in $config.scenes) { $sc.levels.PSObject.Properties.Remove($id) }
    }
}
