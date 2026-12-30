{
    # Saves the current look. With an id, that scene is replaced.
    . ./module/DMX/Dmx-Common.ps1
    $d = $WebEvent.Data
    Invoke-DmxChange {
        param($config)
        $name = Get-DmxName $d.name 'The scene'
        $fade = (Get-DmxFadeMs $d.fade) / 1000
        if (-not $config.fixtures.Count) { throw 'Add a fixture first' }
        $id = [string]$d.id
        $scene = $config.scenes | Where-Object { $_.id -eq $id } | Select-Object -First 1
        if ($id -and -not $scene) { throw 'That scene no longer exists' }
        if ($config.scenes | Where-Object { $_.name -eq $name -and $_.id -ne $id }) { throw "There is already a scene called '$name'" }

        $levels = [ordered]@{}
        foreach ($f in $config.fixtures) { $levels[$f.id] = @(Get-DmxFixtureLevels $f) }
        if ($scene) { $scene.name = $name; $scene.fade = $fade; $scene.levels = [pscustomobject]$levels }
        else {
            $id = New-DmxId
            $config.scenes += [pscustomobject]@{ id = $id; name = $name; fade = $fade; levels = [pscustomobject]$levels }
        }
        return @{ id = $id }
    }
}
