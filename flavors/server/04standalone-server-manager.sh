#!/bin/bash
set -euo pipefail

pacman -S --noconfirm gunicorn python-flask python-pam python-yaml

source_dir=/ctx/flavor/standalone
app_dir=/usr/lib/lyd/server-manager
install -Dm0644 "$source_dir/app.py" "$app_dir/app.py"
install -Dm0644 "$source_dir/create-tls" "$app_dir/create-tls"
install -Dm0755 "$source_dir/compose-projects" /usr/libexec/lyd/compose-projects
install -Dm0644 "$source_dir/static/style.css" "$app_dir/static/style.css"
install -d -m0755 "$app_dir/templates"
install -m0644 "$source_dir"/templates/*.html "$app_dir/templates/"
install -Dm0644 "$source_dir/lyd-server-manager.pam" /usr/lib/pam.d/lyd-server-manager
install -Dm0644 "$source_dir/lyd-server-manager.service" /usr/lib/systemd/system/lyd-server-manager.service

# Allow client connections from private IPv4 networks in the server's LAN zone.
for network in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16; do
    firewall-offline-cmd --zone=public \
        --add-rich-rule="rule family=\"ipv4\" source address=\"$network\" port port=\"9444\" protocol=\"tcp\" accept"
done
systemctl enable lyd-server-manager.service
