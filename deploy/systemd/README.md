# Running the server as a systemd service (LXC container)

`wz-server.service` starts the server at boot from `/root/WZ-EaganRobotics-Management` and
works with the Restart and Shut down buttons on `/system`:

| What happened                          | server.ps1 exit code | systemd          |
|----------------------------------------|----------------------|------------------|
| Restart on `/system`                   | 3                    | starts it again after 2 s |
| Shut down on `/system`                 | 0                    | stays stopped    |
| `systemctl stop wz-server`             | (signal)             | stays stopped    |
| First run, `data/server.json` created  | 99                   | stays stopped    |
| Crash or error                         | other                | starts it again, gives up after 5 tries in 2 minutes |

systemd runs `server.ps1` directly and does the job `start-server.ps1` does by hand, so don't
use `start-server.ps1` inside the service. The unit sets `WZ_SUPERVISOR=1`, which tells
`/system` that Restart can exit the process and be started again (a full restart that loads
`server.ps1` and `WZ-Server-Core.ps1` after a pull).

## Install from the web page

Once the server runs as root in the container (steps 1 and 2 below, then `pwsh ./start-server.ps1`),
open `/system` and press **Install service** in the System service card. It:

1. writes `/etc/systemd/system/wz-server.service` from this file, with `WorkingDirectory=` and
   `ExecStart=` set to the folder and pwsh the server is running from,
2. runs `systemctl daemon-reload` and `systemctl enable wz-server`,
3. sets a one-off timer to start the service in 5 s and shuts the running server down, so the
   service takes over port 80.

The card then shows whether the service is enabled and running, and whether the installed
unit still matches the repo. When the server already runs under the service, the button
reads **Update service** and only rewrites the unit; it applies at the next restart.

Once installed the card also has:

- **Disable at boot** / **Enable at boot**: `systemctl disable` / `enable`. The running server
  is left alone; disabled, it won't start after the container reboots.
- **Uninstall service**: disables the service and deletes the unit file. If the server runs
  under the service it shuts down too (exit 0, so systemd doesn't start it again); start it
  at the console with `pwsh ./start-server.ps1`.

The buttons are disabled when the server isn't on Linux, systemd isn't running, or the server
isn't running as root.

## Install by hand

Run as root inside the container.

1. Install PowerShell 7 and Pode 2.x, and clone the repo into root's home folder.
   On a Debian or Ubuntu container, `deploy/lxc/install.sh` does all of this step:

   ```
   apt-get update && apt-get install -y curl
   curl -fsSLO https://raw.githubusercontent.com/kashitakashi/WZ-EaganRobotics-Management/alpha/deploy/lxc/install.sh
   bash install.sh
   ```

   Or, with PowerShell 7 already installed, by hand:

   ```
   cd /root
   git clone https://github.com/kashitakashi/WZ-EaganRobotics-Management.git
   pwsh -Command "Install-Module Pode -MaximumVersion 2.99.99 -Scope CurrentUser -Force"
   ```

   Check where pwsh is with `command -v pwsh`. The unit expects `/usr/bin/pwsh` (the
   Microsoft apt package). If yours is elsewhere, change the `ExecStart=` path.

2. Create the config. The first run writes `data/server.json` and the HTTPS certificate
   (`data/https`), and exits:

   ```
   cd /root/WZ-EaganRobotics-Management
   pwsh ./server.ps1
   nano data/server.json
   ```

   (If you skip this, the service does the same thing on its first start, stays stopped,
   and `systemctl status wz-server` shows exit code 99. Edit the file, then start it.)

3. Install and start the service:

   ```
   cp /root/WZ-EaganRobotics-Management/deploy/systemd/wz-server.service /etc/systemd/system/
   systemctl daemon-reload
   systemctl enable --now wz-server
   ```

If the repo is in another folder, change both `WorkingDirectory=` and the `ExecStart=` path
in `/etc/systemd/system/wz-server.service`, then `systemctl daemon-reload`.

## Everyday use

```
systemctl status wz-server          # running? last exit code
journalctl -u wz-server -f          # live server log
systemctl restart wz-server         # restart from the console
systemctl start wz-server           # start again after Shut down on /system
```

After a crash loop (5 failed starts in 2 minutes) systemd stops trying. Fix the cause, then
`systemctl reset-failed wz-server && systemctl start wz-server`.

The unit is copied, not linked, so a `git pull` doesn't change the installed copy. If
`wz-server.service` changes in the repo, press **Update service** on `/system`, or copy it
again and run `systemctl daemon-reload`.
