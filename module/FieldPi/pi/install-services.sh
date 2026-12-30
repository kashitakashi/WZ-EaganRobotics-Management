#!/bin/bash
# Installs the pin manager and the ledout, estop and sensorin services on this Pi.
#   sudo ./install-services.sh [lights|sensors|empty]
# The word picks the pins to start with, the first time only: lights (default) is the relay
# HAT, sensors is the score sensors. After that, change pins from the management server.
# Safe to run again, for example after a git pull. That restarts every service.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
layout="${1:-lights}"
[[ $EUID -eq 0 ]] || { echo "Run this with sudo."; exit 1; }
[[ "$layout" =~ ^(lights|sensors|empty)$ ]] || { echo "Use lights, sensors or empty."; exit 1; }

# Only fetches what is missing, so a Pi that has it all needs no internet. Checked by module name,
# because python3-rpi-lgpio (Pi 5) also provides RPi.GPIO and apt would swap it out.
missing="$(python3 - <<'PY'
from importlib.util import find_spec
def have(name):
    try:
        return find_spec(name) is not None
    except ImportError:
        return False
for module, package in (("flask", "python3-flask"), ("requests", "python3-requests"),
                        ("RPi.GPIO", "python3-rpi.gpio"), ("gpiozero", "python3-gpiozero")):
    if not have(module):
        print(package)
PY
)"
if [[ -n "$missing" ]]; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get -o DPkg::Lock::Timeout=300 update
    # shellcheck disable=SC2086
    apt-get -o DPkg::Lock::Timeout=300 install -y $missing
fi

cd "$repo"
if [[ ! -e pins.json ]]; then
    python3 - "$layout" <<'PY'
import sys
import pinmap
pinmap.save({pin: {"use": use} for pin, use in pinmap.LAYOUTS[sys.argv[1]].items()})
PY
    echo "Made pins.json with the $layout pins"
fi
if [[ ! -s manager/key ]]; then
    (umask 077; python3 -c 'import secrets; print(secrets.token_hex(12))' > manager/key)
fi

for name in manager ledout estop sensorin; do
    awk -v dir="$repo/$name" '/^WorkingDirectory=/ { print "WorkingDirectory=" dir; next } { print }' \
        "$name/$name.service" > "/etc/systemd/system/$name.service"
done
systemctl daemon-reload
systemctl enable manager
systemctl restart manager
status=0
python3 manager/main.py --sync || status=$?

echo
echo "Add this Pi on the management server, Field > Field Pis:"
echo "  address: $(hostname -I | awk '{ print $1 }')    port: 8088"
echo "  key:     $(cat manager/key)"
exit $status
