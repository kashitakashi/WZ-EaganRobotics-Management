# FreeKiosk module

Register [FreeKiosk](https://github.com/RushB-fr/freekiosk) Android tablets and manage them
from the WZ server through the FreeKiosk REST API
([docs](https://github.com/RushB-fr/freekiosk/blob/main/docs/rest-api.md)).

## Tablet setup

On each tablet: tap the secret button 5 times, enter the PIN, open **Advanced**, turn on
**Enable REST API**, note the port (default 8080) and set an API key if you want one.

## Pages

| Page | What it does |
|---|---|
| `/kiosk` | List kiosks with live status, register a new one, send a URL / reload / wake / screen on-off to every kiosk |
| `/kiosk/:id` | One kiosk: status, open a URL, reload, clear cache, screen, brightness, auto brightness, screensaver, volume, beep, toast, text-to-speech, screenshot, restart app, PIN screen, lock, reboot, edit or remove |

The URL boxes suggest this server's own display pages (station signs, fullscreen, overlay).
On a kiosk's page, the Red 1-3 / Blue 1-3 buttons send that station's sign page
(`/arena/station/R1` ...) to the tablet straight away; tick **Number only** first to add `?small=1`.
On `/kiosk`, each row's **Station sign** menu does the same for that kiosk.
They use the address the page was opened with, so open `/kiosk` by the server's IP.

## API (this server)

| Method | Path | Body |
|---|---|---|
| GET | `/api/kiosk/list` | |
| POST | `/api/kiosk/register` | `{ name, host, port, apiKey, location }`, add `id` to update (blank `apiKey` keeps the saved key, `clearKey: true` removes it) |
| POST | `/api/kiosk/broadcast` | `{ action, ... }`, optional `ids: [...]` to limit it |
| GET | `/api/kiosk/:id/status` | |
| GET | `/api/kiosk/:id/screenshot` | PNG |
| POST | `/api/kiosk/:id/command` | `{ action, ... }` |
| POST | `/api/kiosk/:id/remove` | |

Actions: `url` (`url`), `reload`, `wake`, `screenOn`, `screenOff`, `screensaverOn`, `screensaverOff`,
`brightness` (`value` 0-100), `autoBrightnessOn`, `autoBrightnessOff`, `volume` (`value` 0-100),
`toast` (`text`), `tts` (`text`), `beep`, `audioStop`, `clearCache`, `restartUi`, `openSettings`, `lock`, `reboot`.
Only these actions are forwarded; FreeKiosk's `/api/js` (run JavaScript) is deliberately not exposed.

Example, point the Red 1 tablet at its station sign:

```bash
curl -X POST http://SERVER/api/kiosk/<id>/command -H "Content-Type: application/json" \
     -d '{"action":"url","url":"http://SERVER/arena/station/R1?kiosk"}'
```

## HTTPS

FreeKiosk does not open pages with the server's self-signed certificate, so tablets stay on
HTTP. The server allows that for registered tablets only, by IP address: register a tablet by
its IP address, not a host name, and use `http://` addresses for its pages.

## Storage

Kiosks are saved in `./data/freekiosk.json` (gitignored). API keys stay in that file:
they are not put in Pode state (`state.json`) and are never sent to the browser.
