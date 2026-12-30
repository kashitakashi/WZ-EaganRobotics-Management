# System module

Server admin page at `/system` (menu: System > Server Admin).

- **Code**: current branch, commit, tracking branch with ahead/behind, last fetch, local changes,
  and the last 20 commits.
- **Fetch** (`git fetch --all --prune`), **Pull** (`git pull --ff-only`) and **Switch branch**
  (`git switch`, only to a branch that already exists locally or on a remote).
- **Source**: swap the server between code sources listed in `sources.json`: the Test2220 team
  repo (**Stable**) and the kashitakashi fork (**Rapid testing**). Pick a source, then a branch, then Switch.
- **Restart** and **Shut down** the server. Both save Pode state first.

Pull, switch, restart and shut down ask for confirmation on the page, and the API refuses them
unless the request is JSON with `{ "confirm": "<action>" }`.

## Server Logs (/system/logs)

Menu: System > Server Logs. Shows what the server has logged, newest first, with filters for
log, level, period and text. **Download** saves the filtered view as a text file to attach to
a bug report or send to someone.

- **Server messages**: module messages written with `Write-WZLog` (FMS, music, scoring, module
  loading), plus every web request that failed (status 400 or more).
- **Pode errors**: Pode's error log (route exceptions with stack traces, warnings).
- **Web requests**: every request, only while turned on from the page; it turns itself off
  after the time picked (15 minutes to 4 hours).
- **Service journal**: when the server runs as the `wz-server` systemd service, the last lines
  of `journalctl -u wz-server` (everything the server printed, across restarts), with download.

Logs are JSON lines in `./log/<log>_<date>.log` (gitignored), kept 14 days. The page and the
downloads mask the Beefweb password, FreeKiosk API keys, and anything written as
`password=`, `apiKey:`, `token=` or an HTTP Basic/Bearer credential. The files on disk are not
masked. The rules are in `WZ-Logging.ps1` at the repo root.

To log from module code: `Write-WZLog "message" -Level Warning -Source mymodule`. It prints to
the terminal as before and adds the line to the server log. It is defined in
`WZ-Server-Core.ps1`, so it works in every route, timer and websocket script.

## Only fixed git commands

The page cannot run arbitrary commands. Each route runs one fixed `git` command with no shell.
The only value from the browser that reaches git is a branch name, and only when it exactly
matches a branch from `git for-each-ref`. A switch is refused while tracked files have changes.
Git never prompts (`GIT_TERMINAL_PROMPT=0`), so a remote that needs a password fails instead of
hanging; set up credentials at the server's console. Commands time out after 60 s (120 s for
fetch and pull).

There is no login on this server, so anyone who can open the site can use this page.
To turn it off on a machine, add `"System"` to `disabledModules` in `data/server.json`.

## Sources (kashitakashi / Test2220)

`module/System/sources.json` lists the GitHub repos the page offers. `channel` is the tag shown
in front of the name: Test2220 is Stable, kashitakashi is Rapid testing. A source is matched to an
existing git remote by URL (https or ssh, `.git` or not), so a clone of the fork shows its
`origin` as "kashitakashi". A source with no remote yet shows **Add this source**, which runs
`git remote add <id> <url>` with the URL from `sources.json` (the browser only sends the id) and
fetches it. Fetch then covers every remote.

Switching to a branch from another source creates a local branch tracking it. If the plain name
is taken by another source (both repos have `alpha`), the new branch is named `<remote>-<branch>`,
for example `test2220-alpha`. If a local branch already tracks the chosen remote branch, the
switch uses it (Pull to bring it up to date).

Code from a source that does not include this module has no `/system` page, so after a switch
and restart onto it, switching back has to be done at the server's console.

## Restart: run the server with start-server.ps1

```
pwsh ./start-server.ps1
```

`start-server.ps1` runs `server.ps1` in a child PowerShell process and starts it again when it
exits with code **3**. Restart on `/system` writes `restart` to `data/.server-exit` and stops
Pode; `server.ps1` reads that file and exits 3. A new process loads every file again, including
`server.ps1` and `WZ-Server-Core.ps1`, so use this after a pull or branch switch.

| server.ps1 exit code | meaning                                   | start-server.ps1 |
|----------------------|-------------------------------------------|------------------|
| 0                    | Ctrl+C, or Shut down on `/system`         | stops            |
| 3                    | Restart on `/system`                      | starts it again  |
| 99                   | first run, `data/server.json` was created | stops, edit the config |
| other                | error                                     | stops            |

If the server was started with `./server.ps1` directly, Restart falls back to
`Restart-PodeServer`: modules, routes and views reload in the same process, but changes to
`server.ps1` itself do not. The page shows which restart you will get.

After Shut down nothing starts the server again; start it at the server's console.

## System service

The System service card installs `deploy/systemd/wz-server.service` (Linux, systemd, server
running as root only) and hands the running server over to it. Disable/Enable at boot and Uninstall service are there too. See `deploy/systemd/README.md`.
Under the service, Restart and Shut down work the same as with `start-server.ps1`.

## Server Config (/system/config)

Menu: System > Server Config. Shows `data/server.json` and lets you change it.

- **Settings** has a form for the settings the server knows: `server` (listen address), `https`,
  `FMS`, `FMSConnect`, `stacklight` and `disabledModules`, each with a note on what it does and
  whether it applies now or after a restart. **JSON** edits the whole file as text, including
  settings the form has no field for, which are kept as they are.
- **Save** checks the config first (valid JSON, host names, true/false, existing module names,
  `System` never in `disabledModules`, same capitals as the server reads) and shows what
  changes and what needs a restart. Nothing is written while a check fails.
- Before every save the current file is copied to `data/config-backups/server_<time>.json`
  (gitignored, newest 20 kept). **Load** puts a backup in the editor; Save then restores it.
- Values of keys that look like secrets (`password`, `token`, `secret`, `apiKey`, ...) are sent
  to the page as `********`. Sending `********` back keeps the saved value.
- After a save that needs it, the page shows **Restart server** (the same restart as above) and
  reloads once the server is back. `WZ-Server-Core.ps1` reads `data/server.json` again on every
  start, so a reload in place picks up a new address or FMS too. `stacklight` is read on every
  FMS update, so it needs no restart.

Rules: `System-Config.ps1`. Routes: `api/config-*.ps1`. Page: `menu/config.pode`,
`public/js/system-config.js`.

## Files

- `routes.ps1` reads `System-Common.ps1` once at startup and passes it to each route with
  `$using:SysCommonCode`, so the routes keep working after a pull or switch changes the files
  on disk.
- `api/*.ps1` one file per route. Page script: `public/js/system.js`, views: `menu/index.pode` and `menu/modules.pode`, menu links: `menu/menu.json`.
