#!/bin/sh
# Installs the Pi services. The server sends this over SSH with the files in pi/ and runs it as root:
#   sh pi-install.sh <folder with the files>
# The install itself runs detached ("run"), so a lost connection can't stop it half way through apt.
dest=/opt/rpi-networkgpio
log=/var/log/fieldpi-install.log

# services with our names that were set up some other way
others() {
    for u in ledout sensorin estop estop-buttons; do
        [ -n "$(systemctl show -p FragmentPath --value "$u" 2>/dev/null)" ] || continue
        [ "$(systemctl show -p WorkingDirectory --value "$u")" = "$dest/$u" ] || echo "$u"
    done
}

if [ "$1" = run ]; then
    # a Pi that already drives lights or reads sensors keeps the standard pins for that. Any other
    # Pi starts with none: driving a pin that has a button on it could damage the Pi.
    layout=empty
    old=$(others)
    for u in $old; do
        cp -p "$(systemctl show -p FragmentPath --value "$u")" "/etc/systemd/system/$u.service.before-fieldpi" || exit 1
        case "$u" in
            ledout) layout=lights ;;
            sensorin) [ "$layout" = lights ] || layout=sensors ;;
        esac
    done
    # this replaces the ledout, estop and sensorin units, after the packages are in
    bash "$dest/install-services.sh" "$layout" 9>&- || exit 1
    case " $(echo $old) " in *" estop-buttons "*) systemctl disable --now estop-buttons ;; esac
    exit 0
fi

exec 9> /run/fieldpi-install.lock
flock -n 9 || exit 13
umask 022
mkdir -p "$dest" && cp -R "$1/pi/." "$dest/" && chown -R root:root "$dest" || exit 12
rm -f "$log.done"
(umask 077; : > "$log")
setsid sh -c 'sh "$1" run > "$2" 2>&1; echo $? > "$2.done"' _ "$0" "$log" < /dev/null > /dev/null 2>&1 &
while [ ! -s "$log.done" ]; do sleep 1; done
if [ "$(cat "$log.done")" != 0 ]; then
    # the installer prints the manager key, which must not end up on the page
    grep -v '^ *key:' "$log" | tail -n 6
    exit 14
fi
echo "WZKEY:$(cat "$dest/manager/key")"
