{
            
            . ./module/music/Music-Common.ps1
            $apiIPPort = Get-WZMusicPlayerAddress

            # Beefweb playlist for each slot, from the links on the Player Setup page
            # (falls back to a playlist named like the slot)
            try { $Pindex = Get-WZMusicPlaylistIds -Address $apiIPPort }
            catch {
                Write-PodeJsonResponse -StatusCode 502 -Value @{ Player = $WebEvent.Data.Player; error = "Beefweb: $($_.Exception.Message)" }
                return
            }
            Lock-PodeObject -Name "playlistlock" -ScriptBlock {
                Set-PodeState -Name "PlaylistConfig" -Value $Pindex | Out-Null
            }

            $pWalkin = $Pindex.'WalkIn'
            $pStartup = $Pindex.'Gamestartup'
            $pCrowdRally = $Pindex.'CrowdRally'
            $pInbetween = $Pindex.'Inbetween'
            $pWalkout = $Pindex.'Walkout'
            $pTeamIntro = $Pindex.'TeamIntro'
            $pGameOn = $Pindex.'GameOn'

            # Button/automation name -> music slot. Stop with a clear message when the slot
            # has no Beefweb playlist, instead of failing inside the switch below.
            $slotFor = @{ 'Walkin'='WalkIn'; 'Startup'='Gamestartup'; 'Inbetween'='Inbetween'; 'TeamIntro'='TeamIntro'; 'Gameon'='GameOn'; 'WalkOut'='Walkout'; 'CrowdRally'='CrowdRally' }
            $slotKey = $slotFor[[string]$WebEvent.Data.Player]
            if ($slotKey -and -not $Pindex[$slotKey]) {
                Write-PodeJsonResponse -StatusCode 409 -Value @{ Player = $WebEvent.Data.Player; error = "No Beefweb playlist is picked for $slotKey. Pick one on /setup." }
                return
            }

            Lock-PodeObject -Name "currentlyplayingLock" -ScriptBlock{
                $player = $webevent.data.Player
                Set-PodeState -Name 'currentlyplaying' -Value @{"Player" = $player;}
            }
            $action = $WebEvent.Data.Player 
            $payload = New-Object -TypeName psobject
            $payload | Add-Member -MemberType NoteProperty -Name Player -Value $action

            
            try {
                switch ($action) {
                    "Walkin" { 
                        $url = "http://$apiIPPort/api/playlists/$pWalkin/items/0%3A100?columns=%25title%25,%25artist%25,%25album%25"
                        Write-Debug $url
                        $playlist =(Invoke-WZBeefweb -Uri $url)
                        $index = Get-Random -Minimum 0 -Maximum $playlist.playlistItems.totalCount
                        Invoke-WZBeefweb -Uri "http://$apiIPPort/api/player/play/$pWalkin/$index" -Method Post
                        $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value $pWalkin
        
                    }
                    "Startup" { 
                        $playlist =(Invoke-WZBeefweb -Uri "http://$apiIPPort/api/playlists/$pStartup/items/0%3A100?columns=%25title%25,%25artist%25,%25album%25")
                        $index = Get-Random -Minimum 0 -Maximum $playlist.playlistItems.totalCount
                        Invoke-WZBeefweb -Uri "http://$apiIPPort/api/player/play/$pStartup/$index" -Method Post
                        $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value $pStartup

                }
                    "Inbetween" {
                        $playlist = Invoke-WZBeefweb -Uri "http://$apiIPPort/api/playlists/$pInbetween/items/0%3A100?columns=%25title%25,%25artist%25,%25album%25"
                        $index = Get-Random -Minimum 0 -Maximum $playlist.playlistItems.totalCount
                        Invoke-WZBeefweb -Uri "http://$apiIPPort/api/player/play/$pInbetween/$index" -Method Post
                        $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value $pInbetween
                }
                    "TeamIntro" {
                        $playlist = Invoke-WZBeefweb -Uri "http://$apiIPPort/api/playlists/$pTeamIntro/items/0%3A100?columns=%25title%25,%25artist%25,%25album%25"
                        $index = Get-Random -Minimum 0 -Maximum $playlist.playlistItems.totalCount
                        Invoke-WZBeefweb -Uri "http://$apiIPPort/api/player/play/$pTeamIntro/$index" -Method Post 
                        $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value $pTeamIntro 

                    }
                    "Gameon" {
                        $playlist = Invoke-WZBeefweb -Uri "http://$apiIPPort/api/playlists/$pGameOn/items/0%3A100?columns=%25title%25,%25artist%25,%25album%25"
                        $index = Get-Random -Minimum 0 -Maximum $playlist.playlistItems.totalCount
                        Invoke-WZBeefweb -Uri "http://$apiIPPort/api/player/play/$pGameOn/$index" -Method Post
                        $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value $pGameOn
                    }
                    "WalkOut" {
                        $playlist =(Invoke-WZBeefweb -Uri "http://$apiIPPort/api/playlists/$pWalkOut/items/0%3A100?columns=%25title%25,%25artist%25,%25album%25")
                        $index = Get-Random -Minimum 0 -Maximum $playlist.playlistItems.totalCount
                        Invoke-WZBeefweb -Uri "http://$apiIPPort/api/player/play/$pWalkOut/$index" -Method Post
                        $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value $pWalkout
        

                    }
                    "CrowdRally" {
                        $index = $Webevent.Data.Crowdrallysong
                        Invoke-WZBeefweb -Uri "http://$apiIPPort/api/player/play/$pCrowdRally/$index" -Method Post  
                        $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value $pCrowdRally

                    }
                    "pauseAll" {
                        Invoke-WZBeefweb -Uri "http://$apiIPPort/api/player/pause" -Method Post
            
                        $payload | Add-Member -MemberType NoteProperty -Name playlistID -Value "Paused"
                            }
                    Default {}  
                }
            }
            catch {
                Write-PodeJsonResponse -StatusCode 502 -Value @{ Player = $action; error = "Beefweb: $($_.Exception.Message)" }
                return
            }
            Write-PodeJsonResponse -Value $payload
        }