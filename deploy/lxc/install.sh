#!/usr/bin/env bash
# Sets up the WZ management server inside an LXC container that already exists.
# Run as root inside the container (Debian 12/13 or Ubuntu 22.04 and later):
#
#   bash install.sh
#
# It installs PowerShell 7 (Microsoft apt repository) and Pode 2.x (PowerShell Gallery),
# then clones the alpha branch. Safe to run again: it updates what is already there and
# never discards local changes in the clone. The server makes its own HTTPS certificate on the
# first run.
#
# Optional settings, as environment variables:
#   WZ_BRANCH   branch to check out   (default: alpha)
#   WZ_REPO     repository to clone   (default: the kashitakashi fork)
#   WZ_DIR      where the clone goes  (default: /root/WZ-EaganRobotics-Management, the
#               folder deploy/systemd/wz-server.service expects)
set -euo pipefail

WZ_BRANCH="${WZ_BRANCH:-alpha}"
WZ_REPO="${WZ_REPO:-https://github.com/kashitakashi/WZ-EaganRobotics-Management.git}"
WZ_DIR="${WZ_DIR:-/root/WZ-EaganRobotics-Management}"
# server.ps1 loads Pode with the same limit; Pode 3 is not supported.
PODE_MAX_VERSION="2.99.99"

step() { printf '\n==> %s\n' "$*"; }
die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "Run this script as root."
[ -r /etc/os-release ] || die "/etc/os-release is missing, so the Linux version is unknown."
. /etc/os-release
case "${ID:-}" in
    debian | ubuntu) ;;
    *) die "This script supports Debian and Ubuntu containers, not '${ID:-unknown}'." ;;
esac
[ "$(dpkg --print-architecture)" = "amd64" ] || die "This script supports amd64 containers only."

export DEBIAN_FRONTEND=noninteractive

step "Installing git and download tools"
apt-get update
apt-get install -y ca-certificates curl git

step "Installing PowerShell 7"
if ! dpkg -s packages-microsoft-prod >/dev/null 2>&1; then
    deb="$(mktemp --suffix=.deb)"
    trap 'rm -f "$deb"' EXIT
    curl -fsSL -o "$deb" "https://packages.microsoft.com/config/${ID}/${VERSION_ID}/packages-microsoft-prod.deb" ||
        die "Microsoft has no package repository for ${ID} ${VERSION_ID}, or it could not be reached."
    dpkg -i "$deb"
    apt-get update
fi
apt-get install -y powershell
pwsh -NoLogo -NoProfile -Command '"PowerShell $($PSVersionTable.PSVersion)"'

step "Installing Pode (up to $PODE_MAX_VERSION)"
PODE_MAX_VERSION="$PODE_MAX_VERSION" pwsh -NoLogo -NoProfile -NonInteractive -Command '
    $ErrorActionPreference = "Stop"
    $max = $env:PODE_MAX_VERSION
    Install-Module -Name Pode -MaximumVersion $max -Scope AllUsers -Force
    Import-Module -Name Pode -MaximumVersion $max
    "Pode $((Get-Module Pode).Version)"
'

step "Getting the $WZ_BRANCH branch"
if [ -d "$WZ_DIR/.git" ]; then
    git -C "$WZ_DIR" fetch origin "$WZ_BRANCH"
    git -C "$WZ_DIR" checkout "$WZ_BRANCH"
    git -C "$WZ_DIR" merge --ff-only FETCH_HEAD
elif [ -e "$WZ_DIR" ] && [ -n "$(ls -A "$WZ_DIR")" ]; then
    die "$WZ_DIR already has files in it but is not a git clone. Move it away and run this again."
else
    git clone --branch "$WZ_BRANCH" "$WZ_REPO" "$WZ_DIR"
fi

cat <<DONE

Done: $(git -C "$WZ_DIR" log -1 --format='%h %s') ($WZ_BRANCH) in $WZ_DIR

Next:
  cd $WZ_DIR
  pwsh ./server.ps1          # the first run writes data/server.json and the HTTPS
                             # certificate (data/https), and stops
  nano data/server.json      # set "server" to "*" to reach it from other machines,
                             # and "FMS" to the address of the FMS
  pwsh ./start-server.ps1    # then open https://<container address>/

To start it at boot, press Install service on /system, or see deploy/systemd/README.md.
DONE
