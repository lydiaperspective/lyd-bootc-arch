#!/bin/bash
set -ouex pipefail

# Headless server: no desktop. Managed over SSH and Cockpit (https://<address>:9090).
# podman, tailscale and QEMU/libvirt come from base/. cockpit-packagekit is left out: packages can't be updated on
# a running image.
pacman -S --noconfirm \
    cockpit \
    cockpit-files \
    cockpit-machines \
    cockpit-podman \
    cockpit-storaged \
    firewalld \
    podman-compose \
    tuned \
    pcp

# Resolve unqualified Podman image names against Docker Hub by default.
# Keep this server-only: other flavors can choose their own registry policy.
install -d -m 0755 /etc/containers
cat > /etc/containers/registries.conf <<'EOF'
unqualified-search-registries = ["docker.io"]
short-name-mode = "permissive"
EOF

# Open to the network: SSH (already in the default zone), Cockpit, and mDNS for <name>.local
firewall-offline-cmd --zone=public --add-service=cockpit --add-service=mdns

# Enable Podman's rootless restart service for every user. Combined with
# loginctl enable-linger (lyd setup server), this restores rootless containers
# with a restart policy after reboot, even when the user is not logged in.
test -f /usr/lib/systemd/user/podman-restart.service
systemctl --global enable podman-restart.service

# podman-restart starts rootful containers with an "always" restart policy again after a reboot.
systemctl enable \
    sshd.service \
    cockpit.socket \
    firewalld.service \
    tuned.service \
