#!/bin/bash
set -euo pipefail

# The server's first-boot storage service creates /var/lydsrv for the first
# regular wheel user. Make every local virtual-console login wait for that
# setup, then start interactive console shells in the shared server-data root.

install -d -m 0755 /etc/systemd/system/getty@.service.d
cat > /etc/systemd/system/getty@.service.d/lyd-storage.conf <<'EOF'
[Unit]
Requires=lyd-setup-storage.service
After=lyd-setup-storage.service
EOF

install -d -m 0755 /etc/profile.d
cat > /etc/profile.d/lyd-server-tty-cwd.sh <<'EOF'
# Only change the starting directory for local virtual-console logins.
# SSH sessions (/dev/pts/*), graphical terminals, and users who deliberately
# set another working directory are left alone.
if [[ $- == *i* ]] &&
   [[ -t 0 ]] &&
   [[ "$(tty 2>/dev/null || true)" =~ ^/dev/tty[0-9]+$ ]] &&
   [[ "$PWD" == "$HOME" ]] &&
   [[ -d /var/lydsrv ]]; then
    cd /var/lydsrv
fi
EOF
chmod 0644 /etc/profile.d/lyd-server-tty-cwd.sh
