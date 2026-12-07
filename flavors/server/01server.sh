#!/bin/bash
set -ouex pipefail

# Headless server: no desktop. Managed over SSH and Cockpit (https://<address>:9090).
# podman itself comes from base/. cockpit-packagekit is left out: packages can't be updated on
# a running image.
pacman -S --noconfirm \
    cockpit \
    cockpit-files \
    cockpit-machines \
    cockpit-podman \
    cockpit-storaged \
    firewalld \
    tailscale \
    podman-compose

# Virtual machines, for cockpit-machines
pacman -S --noconfirm \
    libvirt \
    qemu-base \
    virt-install \
    edk2-ovmf \
    dnsmasq

# /var isn't part of the image, so create the default VM disk folder at boot
echo 'd /var/lib/libvirt/images 0711 root root -' > /usr/lib/tmpfiles.d/libvirt-images.conf

# Open to the network: SSH (already in the default zone), Cockpit, and mDNS for <name>.local
firewall-offline-cmd --zone=public --add-service=cockpit --add-service=mdns

# podman-restart starts containers with a "always" restart policy again after a reboot
systemctl enable \
    sshd.service \
    cockpit.socket \
    firewalld.service \
    tailscaled.service \
    libvirtd.socket \
    podman-restart.service
