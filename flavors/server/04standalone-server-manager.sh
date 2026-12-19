#!/bin/bash
set -euo pipefail

pacman -S --noconfirm gunicorn python-flask python-pam

source_dir=/ctx/flavor/standalone
app_dir=/usr/lib/lyd/server-manager
install -Dm0644 "$source_dir/app.py" "$app_dir/app.py"
install -Dm0644 "$source_dir/create-tls" "$app_dir/create-tls"
install -Dm0644 "$source_dir/static/style.css" "$app_dir/static/style.css"
install -d -m0755 "$app_dir/templates"
install -m0644 "$source_dir"/templates/*.html "$app_dir/templates/"
install -Dm0644 "$source_dir/lyd-server-manager.pam" /usr/lib/pam.d/lyd-server-manager
install -Dm0644 "$source_dir/lyd-server-manager.service" /usr/lib/systemd/system/lyd-server-manager.service
