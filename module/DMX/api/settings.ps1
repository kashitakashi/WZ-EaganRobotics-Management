{
    . ./module/DMX/Dmx-Common.ps1
    $d = $WebEvent.Data
    Invoke-DmxChange {
        param($config)
        $protocol = [string]$d.protocol
        if ($protocol -notin @('artnet', 'sacn')) { throw 'Protocol must be artnet or sacn' }
        $enabled = [string]$d.enabled -eq 'true'
        $address = ([string]$d.address).Trim()
        if ($address) {
            $ip = $null
            # TryParse also takes short forms such as "10", so check for four numbers first
            if ($address -notmatch '^\d{1,3}(\.\d{1,3}){3}$' -or -not [ipaddress]::TryParse($address, [ref]$ip)) {
                throw 'Node address must be an IPv4 address, like 10.0.100.60'
            }
            $address = $ip.ToString()
        }
        elseif ($protocol -eq 'artnet' -and $enabled) { throw 'Enter the address of the Ethernet-to-DMX node, or press Find nodes' }

        # room is left for all 8 outputs; Art-Net counts from 0 and sACN from 1
        $first = if ($protocol -eq 'sacn') { Get-DmxNumber $d.startUniverse 1 63992 'Universe of output 1' }
                 else { Get-DmxNumber $d.startUniverse 0 32760 'Universe of output 1' }
        $priority = if ([string]$d.priority -eq '') { 100 } else { Get-DmxNumber $d.priority 0 200 'Priority' }
        $scene = [string]$d.startScene
        if ($scene -and -not ($config.scenes | Where-Object { $_.id -eq $scene })) { throw 'That start scene no longer exists' }

        $s = $config.settings
        $s.enabled = $enabled
        $s.protocol = $protocol
        $s.address = $address
        $s.startUniverse = $first
        $s.priority = $priority
        $s.startScene = $scene
        Write-WZLog "DMX output $(if ($enabled) { 'on' } else { 'off' }): $protocol to $(if ($address) { $address } else { 'multicast' }), universe $first" -Source 'dmx'
    }
}
