#!/bin/bash
set -ouex pipefail

# TV-first desktop: Plasma Bigscreen, selected by default in Plasma Login Manager.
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
    discover \
    flatpak-kcm \
    dolphin \
    konsole \
    ark \
    noto-fonts-cjk \
    ttf-liberation

# Fail the build if Arch changes the Bigscreen session entry or package contents.
test -f /usr/share/wayland-sessions/plasma-bigscreen-wayland.desktop

# The HTPC defaults to the TV interface; users can still choose another installed session.
install -Dm644 /ctx/flavor/flatpaks.txt /usr/share/lyd/flatpaks

systemctl enable \
    plasmalogin.service \
    bluetooth.service
