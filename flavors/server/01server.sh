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
    jq \
    rsync

# Validate the migration command at image-build time; it is installed by system_files/.
bash -n /usr/bin/lyd
bash -n /usr/libexec/lyd/server-migrate

# Open to the network: SSH (already in the default zone), Cockpit, and mDNS for <name>.local
firewall-offline-cmd --zone=public --add-service=cockpit --add-service=mdns

# podman-restart starts containers with a "always" restart policy again after a reboot
systemctl enable \
    sshd.service \
    cockpit.socket \
    firewalld.service \
    podman-restart.service \
    lyd-setup-server-storage.service
