#!/bin/bash
set -ouex pipefail

# Graphical apps from the Arch repos. After the desktop, so pacman uses what it already has
# instead of picking something else.
pacman -S --noconfirm \
    pyside6 \
    android-tools \
    rclone \
    opencode

# Install this flavor's Flatpak manifest; the first-boot service installs it.
install -Dm644 /ctx/flavor/flatpaks.txt /usr/share/lyd/flatpaks
