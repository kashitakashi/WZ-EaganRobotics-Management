{
    # Add a fixture, or update one when an existing id is sent.
    . ./module/DMX/Dmx-Common.ps1
    $d = $WebEvent.Data
    Invoke-DmxChange {
        param($config)
        $name = Get-DmxName $d.name 'The fixture'
        $output = Get-DmxNumber $d.output 1 8 'Output'
        $address = Get-DmxNumber $d.address 1 512 'DMX address'
        $channels = @(@($d.channels) -join ',' -split ',' | ForEach-Object { ($_ -replace '\s+', ' ').Trim().ToLowerInvariant() })
        if (-not ($channels -join '')) { throw 'List the channels of the fixture, in order' }
        foreach ($c in $channels) {
            if ($c -notmatch '^[a-z0-9][a-z0-9 /+-]{0,23}$') { throw "Channel name '$c' is not valid. Use letters and numbers, with a comma between channels" }
        }
        $last = $address + $channels.Count - 1
        if ($last -gt 512) { throw "The fixture would end at channel $last, but DMX stops at 512" }

        $id = [string]$d.id
        $old = $config.fixtures | Where-Object { $_.id -eq $id } | Select-Object -First 1
        if ($id -and -not $old) { throw 'That fixture no longer exists' }
        foreach ($f in $config.fixtures) {
            if ($f.id -eq $id -or [int]$f.output -ne $output) { continue }
            $fLast = [int]$f.address + @($f.channels).Count - 1
            if ($address -le $fLast -and $last -ge [int]$f.address) {
                throw "Channels $address-$last overlap '$($f.name)' ($($f.address)-$fLast) on output $output"
            }
        }

        $dropped = 0
        if ($old) {
            $sameChannels = (@($old.channels) -join ',') -eq ($channels -join ',')
            $levels = Get-DmxFixtureLevels $old
            if (-not $sameChannels) {
                # saved levels are by position, so they mean something else now
                foreach ($sc in $config.scenes) {
                    if ($sc.levels.PSObject.Properties[$id]) { $sc.levels.PSObject.Properties.Remove($id); $dropped++ }
                }
            }
            $moved = -not $sameChannels -or [int]$old.output -ne $output -or [int]$old.address -ne $address
            if ($moved) { Set-DmxFixtureLevels -Fixture $old -Levels ([byte[]]::new($levels.Count)) }
            $old.name = $name; $old.output = $output; $old.address = $address; $old.channels = $channels
            if ($moved -and $sameChannels) { Set-DmxFixtureLevels -Fixture $old -Levels ([byte[]]$levels) }
        }
        else {
            $id = New-DmxId
            $config.fixtures += [pscustomobject]@{ id = $id; name = $name; output = $output; address = $address; channels = $channels }
        }
        return @{ id = $id; scenesChanged = $dropped }
    }
}
