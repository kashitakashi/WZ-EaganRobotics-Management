# StationDisplay

Full-screen sign that shows the team number for one alliance station.
Built for the WZ-EaganRobotics-Management Pode server.

## URLs

| URL | What it does |
|---|---|
| `/arena/station/R1` ... `/arena/station/B3` | The display page, one screen per station |
| `/arena/station/R2?small=1` | Small format: only the team number is shown |
| `/arena/station/R2?demo=2220` | Layout preview with no FMS connection |
| `/api/arena/station/:pos` | JSON the page polls every 500 ms |

Query parameters combine with `&`, for example `/arena/station/B3?small=1&demo=10412`.
`small` accepts `1`, `true`, `yes` or `on`.

## Files

```
module/StationDisplay/module.json            load order and enable switch
module/StationDisplay/routes.ps1             registers both routes
module/StationDisplay/api/StationDisplay.ps1 JSON handler (reads Pode state)
module/StationDisplay/docs/                  animation preview (GIF)
menu/StationDisplay.pode                     the page
menu/menu.json                               menu link and home page station tiles
public/js/StationDisplay.js                  polling and rendering
public/styles/StationDisplay.css             layout and small mode
```

## What the display shows

- Alliance color fills the screen (red or blue).
- The team number fills the middle and shrinks for 5-digit numbers. A dash
  means FMS has no team assigned to the station.
- Top left: three squares with this station's slot filled in, and the
  station name ("Red 2").
- Bottom bar: robot link (Robot connected, Waiting for robot, Station
  bypassed, No team assigned) and match state (Pre-match, Autonomous, ...).
- A new team assignment replays a short fade-up (see `docs/`). It is skipped
  when the browser asks for reduced motion.
- If the server stops answering, a banner appears and the last team number
  dims. In small mode there is no banner, only the dimmed number.

## API response

```json
{
  "station": "R2", "alliance": "red", "slot": 2,
  "team": 2220, "robotLinked": true, "bypassed": false,
  "fmsConnected": true, "matchState": 0, "stateName": "Pre-match"
}
```

`team` is `null` when FMS has no team assigned. An invalid station returns 404.

## Notes

- No web fonts or CDN assets, so it works on the isolated FMS network. The
  numeral uses Bahnschrift Condensed on Windows and falls back to Arial Narrow
  or Impact elsewhere.
- Keep JavaScript out of the `.pode` view. Pode expands `$` in view files, so
  the only inline script there has none.
- The PowerShell and view were written without a Pode install to run them.
  Try one station on a practice field before match day.
