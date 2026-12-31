# WZ Eagan Robotics Management Server

One server to run the field equipment for Eagan Robotics Week Zero: scoring, stack lights,
audience and driver station displays, match sounds, music and kiosk tablets.

It runs beside the FMS (Cheesy Arena / Freezy Arena), listens to its match data over a
websocket, and is controlled from a web browser. It is written in PowerShell with the
[Pode](https://github.com/Badgerati/Pode) web server.

- [Quick start](#quick-start)
- [Settings](#settings)
- [Modules](#modules)
- [Setting up for an event](#setting-up-for-an-event)
- [Running a match](#running-a-match)
- [Testing without an FMS](#testing-without-an-fms)
- [Updating, restarting and logs](#updating-restarting-and-logs)
- [Troubleshooting](#troubleshooting)
- [Known gaps](#known-gaps)
- [For developers](#for-developers)

## Quick start

You need:

- PowerShell 7
- Pode 2.x: `Install-Module Pode -MaximumVersion 2.99.99 -Scope CurrentUser`
- git, for the update buttons on the Server Admin page
- ports 80 and 443 free, and permission to use them (on Linux, usually root)

1. Clone the repo and start the server from its folder:

   ```
   git clone -b alpha https://github.com/kashitakashi/WZ-EaganRobotics-Management.git
   cd WZ-EaganRobotics-Management
   pwsh ./start-server.ps1
   ```

   `alpha` has the current modules; `main` is older and has no `start-server.ps1` yet.

2. The first run creates `data/server.json` and an HTTPS certificate, and stops. Edit it (see [Settings](#settings)).
   Change `server` from `localhost`, or other devices will not be able to connect.
3. Run `pwsh ./start-server.ps1` again and open `https://<server address>/`.
   The browser warns about the certificate the first time (see [HTTPS](#https)).

The home page has a tile for every page, and the top menu has the same links.

To start the server at boot on Linux, see [deploy/systemd/README.md](deploy/systemd/README.md).

## Settings

`data/server.json` is read when the server starts, so restart after editing it:

```json
{
    "server": "*",
    "https": true,
    "FMS": "10.0.100.5",
    "FMSConnect": true,
    "stacklight": true
}
```

| Setting | Meaning |
| --- | --- |
| `server` | Address to listen on. `*` is every network interface; `localhost` is this computer only. |
| `https` | `true` serves pages over HTTPS and redirects HTTP to it. See [HTTPS](#https). |
| `FMS` | Address of the FMS computer. The server connects to `ws://<FMS>:8080/match_play/websocket`. |
| `FMSConnect` | `false` starts the server without connecting to the FMS. |
| `stacklight` | `true` lets match data drive the stack lights. Set the light addresses first. |
| `disabledModules` | Optional list of modules to leave off on this machine, e.g. `["music"]`. The Modules page is easier. |

Everything in `data/` and `log/` belongs to this machine and is not in git. The other settings
files there are written by the web pages, so you do not need to edit them by hand.

## HTTPS

The first run makes a self-signed certificate in `data/https/` and turns HTTPS on. The server then
answers on port 443, and pages opened with `http://` are redirected to `https://`.

- **Servers set up before HTTPS was added** stay on HTTP. Turn on **Use HTTPS** at
  System > Server Config and restart. The certificate is made at that start.
- **Browser warning:** nobody vouches for a self-signed certificate, so each browser warns once.
  Continue past it, or install `data/https/server.crt` as a trusted root certificate on the device.
  OBS browser sources show no warning page to continue past, so do this on the streaming computer.
- **New certificate:** it lasts about 27 months and is replaced at the first start in its last 30 days. It
  lists the server's names and IP addresses from when it was made. If those change, delete
  `data/https` and restart. Devices then warn again.
- **Still on HTTP**, because these cannot use a self-signed certificate: the E-stop API
  (`/api/arena/estop`), FreeKiosk tablets registered by IP address, and calls the server makes to
  itself. Files in `public/` (scripts, images, sounds) are also served on both.
- Other programs that call this server's API need the `https://` address and must accept the certificate.
- If the certificate cannot be made or read, the server starts on HTTP only and logs an error.

## Modules

Each folder in `module/` is a module. Turn them on or off at **System > Modules**
(`/system/modules`), then press Restart. A module that is off takes its pages and menu links with it.

| Module | On by default | What it does |
| --- | --- | --- |
| `arena` | Yes | Core arena pages, FMS match state, match sounds and audience displays |
| `Game2026` | Yes | 2026 scoring, scorekeeper data, hub shift timing and the FMS message handler |
| `Stacklight` | Yes | Addresses and manual control of the stack light controllers |
| `music` | Yes | Music control and automatic playlist changes through foobar2000 with Beefweb |
| `StationDisplay` | Yes | Full-screen team number sign for each driver station ([readme](module/StationDisplay/readme.md)) |
| `FreeKiosk` | Yes | Registers and controls FreeKiosk Android tablets ([readme](module/FreeKiosk/readme.md)) |
| `System` | Always | Server admin, modules and logs ([readme](module/System/readme.md)) |
| `GameTemplate` | No | Starting point for next season's game module ([readme](module/GameTemplate/README.md)) |
| `network` | No code yet | Planning notes for UniFi network control. It appears in the module list but does nothing. |

Keep `arena` and `Game2026` on for a 2026 event. The scoring pages, displays and FMS connection need both.

### Pages

| Menu | Page | Address | Use it to |
| --- | --- | --- | --- |
| Match | Scorekeeper | `/arena/scorekeeper` | Enter tower levels and fouls, and see the live score |
| Match | Announcer | `/arena/Announcer` | Read the live score breakdown |
| Match | Test Arena | `/arena/Test` | Turn on test mode, add points by hand and play match sounds |
| Field | Stack Lights | `/arena/stack` | Set each stack light relay on, blinking or off by hand |
| Field | Stack Setup | `/api/arena/Stack/config` | Set the stack light controller addresses |
| Field | Rules | `/arena/rules` | Add or replace a rule in this server's foul list |
| Audio | Music | `/music` | Switch playlists, pick a crowd rally song or stop the music |
| Audio | Game Audio | `/arena/Audiance/AudioPlayback` | Play match sounds on the sound computer |
| Displays | Overlay | `/arena/Audiance/game` | Show the green-screen score bug for the stream |
| Displays | Fullscreen | `/arena/final` | Show the audience score screen |
| Displays | Stations | `/arena/station/R1` to `/arena/station/B3` | Show a team number at each driver station |
| Displays | Kiosks | `/kiosk` | Control the FreeKiosk tablets |
| System | Player Setup | `/setup` | Set the Beefweb address, login and playlists |
| System | Nexus | `/nexus` | Save the Nexus API key and event key for `WZNexus Link.ps1` |
| System | WS Test | `/arena/wstest` | Send a test message to connected browsers |
| System | Logs | `/arena/log` | Browse the files in `log/`, including saved match results |
| System | Server Admin | `/system` | Update, switch branch, restart, shut down or install the service |
| System | Server Logs | `/system/logs` | Search and download the server's messages and errors |
| System | Modules | `/system/modules` | Turn modules on or off |

> **There is no login.** Anyone who can reach the server can open every page, including
> restart and shut down. Keep it on the field network, not on public Wi-Fi or the internet.

## Setting up for an event

1. **FMS.** Start Cheesy Arena or Freezy Arena first, then this server. If the FMS was not
   running when the server started, restart the server from **System > Server Admin**.
2. **Stack lights.** On **Field > Stack Setup**, enter the address and port (normally 80) of the
   red, blue and middle controllers and press Save. Test them on
   **Field > Stack Lights**. Then set `"stacklight": true` in
   `data/server.json` and restart. Leave it `false` when the controllers are not connected.
3. **Music.** Install the Beefweb component in foobar2000. On **System > Player Setup**, enter
   its address and port (8880 by default), and the user name and password if Beefweb requires
   them. Then pick a playlist for each part of the event and press Save playlists.
4. **Match sounds.** Open **Audio > Game Audio** on the computer connected to the speakers and
   leave it open. Click the page once so the browser allows sound, and test it from **Match > Test Arena**.
5. **Audience displays.** Open **Overlay** on the stream computer and **Fullscreen** on the
   projector, then press F11.
6. **Station signs.** Open `/arena/station/R1` to `B3` on the six driver station screens. Add
   `?small=1` to show only the number.
7. **Tablets.** Turn on the REST API in FreeKiosk on each tablet and register it on
   **Displays > Kiosks**. You can then send a station sign to a tablet from that page.

## Running a match

Load and start matches in the FMS as usual. With the FMS connected, the server does this by itself:

| When | What happens |
| --- | --- |
| Before the match | Driver station lights blink until the robot links. The middle green light blinks when the FMS is ready to start. |
| Auto starts | The start sound plays and the music changes to the Game On playlist. |
| Auto ends | The alliance with more auto fuel points is active in shifts 2 and 4, and the other in shifts 1 and 3. A tie is decided at random. |
| Teleop | Sounds mark each shift change. Hub lights show the active alliance and blink for the last 3 seconds of a shift. |
| Match ends | The end sound plays and the music changes to the In Between playlist. |
| FMS returns to pre-match | The result is saved as `log/<match>.json` and the score resets to zero. If a match is played again, the earlier result is kept as `log/<match>_<time>.json`. |

People still need to:

- enter tower levels and fouls on **Match > Scorekeeper**. Do this before the FMS returns to
  pre-match, because the score resets then.
- choose the Walk In, Game Startup, Team Intro, Crowd Rally and Walk Out music on **Audio > Music**.

Field sensors add fuel points with `POST /api/arena/points/red/1` or `/api/arena/points/blue/1`,
where the last number is the points to add. Points only count during a match or in test mode, and
in teleop only while that alliance's hub is active.

## Testing without an FMS

1. Set `"FMSConnect": false` in `data/server.json` and start the server.
2. On **Match > Test Arena**, turn **Test Mode** on. You can now add points and play sounds.
3. Check the score on the Announcer page.
4. Open `/api/arena/reset` to set the score back to zero, and turn Test Mode **off** before a real match.

Add `?demo=2220` to a station sign address to preview it with a team number. To test music without
foobar2000, use [PODE-BeefwebEmulator](https://github.com/kashitakashi/PODE-BeefwebEmulator).

## Updating, restarting and logs

On **System > Server Admin** (`/system`):

- **Update:** press Fetch, then Pull, then Restart. New code is not used until the restart.
- **Change version:** pick a source (Test2220 is Stable, kashitakashi is Rapid testing) and a
  branch, press Switch, then Restart. A version without the System module has no `/system` page,
  so you would have to switch back at the server's console.
- **Shut down:** the server stays off until someone starts it at its console.

Do not restart during a match, because the current score is lost.

Use `start-server.ps1` rather than `server.ps1`. With `server.ps1` alone, the Restart button
reloads the pages and modules but not changes to `server.ps1` itself.

**System > Server Logs** shows messages and errors for the last 14 days. Its Download button saves
the current view as a text file, with passwords and API keys hidden.

## Troubleshooting

| Problem | Try this |
| --- | --- |
| The server stops straight after the first start | This is expected. Edit `data/server.json` and start it again. |
| The site only opens on the server itself | Set `server` to `*`, restart, and allow port 80 through the firewall. |
| No teams, timer or match state | Check `FMS` and `FMSConnect`, and make sure the FMS is running. The server connects again by itself within a few seconds. |
| A page or menu link is missing | Its module, or one it needs, is off. Check **System > Modules** and restart. |
| Music does not change | Check that Beefweb is reachable and every part has a playlist on **System > Player Setup**. |
| No match sounds | Reload the Game Audio page and click it once. Reload it after every server restart too. |
| Stack lights do not react | Test them on **Field > Stack Lights**. Check the addresses on **Field > Stack Setup** and that `stacklight` is `true`. |

If none of that helps, look in **System > Server Logs**.

## Known gaps

- **Rules** (`/arena/rules`): rules are saved in `data/GameRules.json`, but no other page uses them yet.

## For developers

- [module/README.md](module/README.md): how modules load, and how to add one with pages and menu links.
- [module/GameTemplate/README.md](module/GameTemplate/README.md): how to build next season's game module.
- [module/System/readme.md](module/System/readme.md): server admin, logging and restart behavior.
- [tests/README.md](tests/README.md): stress tests with a mock FMS, light controllers and music player.

| Path | Contents |
| --- | --- |
| `start-server.ps1`, `server.ps1` | Start the server |
| `WZ-Server-Core.ps1` | Endpoints, module loader and FMS connection |
| `WZ-Modules.ps1`, `WZ-Logging.ps1` | Module and menu rules, logging |
| `module/` | The modules |
| `views/`, `public/` | Shared page parts, scripts, styles and sounds |
| `data/`, `log/` | This machine's settings and logs (not in git) |
