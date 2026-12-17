# GameTemplate - starting point for a new season's game module

This folder is a **template**. It is built from `module/Game2026` but the scoring,
timing and rules are placeholders. It is **disabled** in `module.json`, so the
server skips it (you will see `Module 'GameTemplate' disabled, skipping` at start-up).

Even if it were enabled it would not clash with Game2026: its routes are under
`/api/game/...` and `/game/...`, and its Pode state and lock names start with the
folder name (`GameTemplatePoints`, `GameTemplateLock`).

## What is in here

| File | What it does | Game2026 equivalent |
|---|---|---|
| `module.json` | `"enabled": false`, order 20 | `module.json` |
| `config/scoring.json` | **Scoring table**: elements, points, caps, groups, foul values | hard coded in `score.ps1` / `scorekeeper.ps1` |
| `config/gametiming.json` | **Match timing** in game seconds | `config/gametiming.json` |
| `config/GameRules.json` | Rule list for referees (placeholder) | `GameRules.json` |
| `Game-Common.ps1` | Helpers: load config, work out the period, total the score, change a counter | logic copied into every route file |
| `init.ps1` | Creates `<Folder>Points` state and `<Folder>Lock` | `init.ps1` (`points`, `StackState`) |
| `routes.ps1` | Registers the page and `/api/game/*` | `routes.ps1` (`/api/arena/*`) |
| `api/score.ps1` | `GET /api/game/score` totals + breakdown | `routes/API/score.ps1` |
| `api/scorekeeper.ps1` | `GET/POST /api/game/scorekeeper` | `routes/API/scorekeeper.ps1` |
| `api/points.ps1` | `POST /api/game/points/:alliance/:score` (field sensors) | `routes/API/ArenaScoring.ps1` |
| `api/period.ps1` | `GET /api/game/period` | `/api/arena/Shifttiming` |
| `api/reset.ps1` | `GET/POST /api/game/reset` | `/api/arena/reset` |
| `menu/scorekeeper.pode` + `public/js/gametemplate-scorekeeper.js` | Scorekeeper page built from `scoring.json` | `module/arena/menu/Scorekeeper.pode` + `public/js/scorekeeper.js` |
| `menu/menu.json` | Game Scorekeeper link in the Match menu and on the home page | Scorekeeper links in `module/arena/menu/menu.json` |

Look for `CHANGE ME` comments for the spots that need game specific code.

## Starting a new season

1. Copy the folder: `module/GameTemplate` -> `module/Game2027`.
   The module reads its own folder name, so no paths inside it need editing.
2. In the copy's `module.json` set `"enabled": true` and a real description.
3. Edit `config/scoring.json` with the game manual's scoring table:
   - one entry in `elements` per thing the scorekeeper counts (`points` each, optional `max`);
   - put elements that share a limit in one `group` (e.g. 3 robots, each on one climb level);
   - set `fouls.minor.points` / `fouls.major.points` (foul points go to the opponent);
   - set `sensor.enabled` false if nothing on the field posts points automatically.
4. Edit `config/gametiming.json`: `autoend`, `pause`, `endgamestart`, `totaltime` in game seconds.
   Add your own marks (Game2026 had `endshift1..4` and `endshiftNwarn`).
5. Add game specific periods in `Get-GamePeriod` (`Game-Common.ps1`) and any
   "does this count right now" rule in `api/points.ps1`.
6. Replace `config/GameRules.json` with the new rules.
7. Run the server with the module enabled and open `/game/scorekeeper`:
   the buttons and score table follow `scoring.json` with no HTML changes.
   Use Test Arena (`/api/arena/test`) to score outside a real match.

## Taking over from Game2026

Running two game modules at once works (no clashes) but the displays only follow one.
To make the new module the live one:

1. Set `"enabled": false` in `module/Game2026/module.json`
   (or add `"Game2026"` to `disabledModules` in `data/server.json`).
2. These files outside the module still point at Game2026 and need updating:
   - `WZ-Server-Core.ps1`: the FMS websocket uses
     `./module/Game2026/routes/CAWebSocketClient.ps1`. That file mixes
     game-neutral work (arena status, driver station stack lights, match state,
     music, match log) with Game2026 only work (hub lights per shift, the
     auto-leader shift decision, shift sound cues, and the `points` reset /
     `./log/<match>.json` at PostMatch -> PreMatch). Copy it into the new module,
     keep the neutral parts, swap the game parts, and point `WZ-Server-Core.ps1` at the copy.
   - `module/arena/api/Test-Arena.ps1` reads Game2026's `gametiming.json` and the `points` state.
   - Pages that call Game2026's API: `views/shared/scorematrix.pode` (used by
     AnnouncerDisplay, testArena, stacklightTest), `public/js/scorekeeper.js`,
     `public/js/testArena.js`, `public/js/stacklightTest.js`, and the links in
     `module/arena/menu/menu.json` that require Game2026. Point them at
     `/api/game/score` and `/game/scorekeeper`, or build new displays from `/api/game/score`.
   - Game2026's stack light routes (`/api/arena/Stack/*`, `Arena_stackForceUpdate.ps1`)
     are game specific; add the new game's equivalent in the new module's `routes.ps1`.
3. If you want to keep the template's page under a new name, copy
   `menu/scorekeeper.pode`, `menu/menu.json` and `public/js/gametemplate-scorekeeper.js` and update the
   path in `routes.ps1` and the `<script>` tag.

## API quick reference

```
GET  /api/game/config
GET  /api/game/score
GET  /api/game/period
GET  /api/game/scorekeeper
POST /api/game/scorekeeper   {"alliance":"red","element":"telePiece","value":3}
POST /api/game/scorekeeper   {"alliance":"blue","element":"minorFoul","delta":1}
POST /api/game/points/red/5  (counts only during auto/tele/end, or in test mode)
POST /api/game/reset
```
