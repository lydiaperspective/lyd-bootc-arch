#!/bin/bash
set -ouex pipefail

# Virtual machines: QEMU with libvirt, plus virt-manager on the desktop flavors. The headless
# server manages them in Cockpit instead.
pacman -S --noconfirm \
    libvirt \
    virt-install \
    edk2-ovmf \
    swtpm \
    dnsmasq

if [[ "$FLAVOR" == server ]]; then
    pacman -S --noconfirm qemu-base
else
    pacman -S --noconfirm qemu-desktop virt-manager
fi

# /var isn't part of the image, so create the default VM disk folder at boot
echo 'd /var/lib/libvirt/images 0711 root root -' > /usr/lib/tmpfiles.d/libvirt-images.conf

# Start the default NAT network for VMs at boot
mkdir -p /etc/libvirt/qemu/networks/autostart
ln -s ../default.xml /etc/libvirt/qemu/networks/autostart/default.xml

# libvirtd starts when something connects to it, and at boot to bring up the network
systemctl enable virtqemud.socket virtnetworkd.socket
