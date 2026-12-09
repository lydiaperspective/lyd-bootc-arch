#!/bin/bash
set -ouex pipefail

# TV-first interface: Plasma Bigscreen, without the conventional Plasma desktop shell/apps.
pacman -S --noconfirm \
    plasma-bigscreen \
    plasma-login-manager \
    plasma-nm \
    plasma-pa \
    bluedevil \
    bluez \
    bluez-utils \
    kdeconnect \
    xdg-desktop-portal-kde \
    qt6-wayland \
    noto-fonts-cjk \
    ttf-liberation

# Bigscreen needs Plasma Workspace, but not the separate plasma-desktop package.
if pacman -Q plasma-desktop >/dev/null 2>&1; then
    echo "Unexpected package: plasma-desktop is installed in the HTPC image." >&2
    exit 1
fi

# Fail the build if Arch changes the Bigscreen session entry or greeter configuration.
test -f /usr/share/wayland-sessions/plasma-bigscreen-wayland.desktop
test -f /etc/plasmalogin.conf.d/10-htpc-bigscreen.conf

systemctl enable \
    plasmalogin.service \
    bluetooth.service
