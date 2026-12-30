{
    . ./module/DMX/Dmx-Common.ps1
    $d = $WebEvent.Data
    Invoke-DmxChange -NoSave {
        param($config)
        $fade = Get-DmxFadeMs $d.fade
        # check everything first, so a bad entry changes nothing
        $todo = @(foreach ($item in @($d.fixtures)) {
            $f = $config.fixtures | Where-Object { $_.id -eq [string]$item.id } | Select-Object -First 1
            if (-not $f) { throw 'That fixture no longer exists' }
            $count = @($f.channels).Count
            if (@($item.levels).Count -ne $count) { throw "'$($f.name)' has $count channels" }
            @{ fixture = $f; levels = [byte[]]@($item.levels | ForEach-Object { Get-DmxNumber $_ 0 255 'Level' }) }
        })
        foreach ($t in $todo) { Set-DmxFixtureLevels -Fixture $t.fixture -Levels $t.levels -FadeMs $fade }
    }
}
