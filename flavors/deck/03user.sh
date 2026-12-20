#!/bin/bash
set -ouex pipefail

# CachyOS's installer writes the user's name into the autologin and Decky Loader settings. Here
# the user is only created on the first boot, so a service does it before the login screen.
install -Dm755 /dev/stdin /usr/libexec/deck-user <<'SCRIPT'
#!/bin/bash
set -euo pipefail

user=$(awk -F: '$3 >= 1000 && $3 < 60000 { print $1; exit }' /etc/passwd)
[[ -n $user ]] || exit 0
home=$(getent passwd "$user" | cut -d: -f6)

sed -i "s|^User=.*|User=$user|" /etc/plasmalogin.conf.d/steam-deckify.conf
sed -i -e "s|^DECKY_USER=.*|DECKY_USER=$user|" \
    -e "s|^DECKY_USER_HOME=.*|DECKY_USER_HOME=$home|" /etc/environment.d/handheld.conf
SCRIPT

install -Dm644 /dev/stdin /usr/lib/systemd/system/deck-user.service <<'UNIT'
[Unit]
Description=Set the Steam Deck autologin user
After=first-user.service
Before=display-manager.service

[Service]
Type=oneshot
ExecStart=/usr/libexec/deck-user

[Install]
WantedBy=multi-user.target
UNIT
systemctl enable deck-user.service
