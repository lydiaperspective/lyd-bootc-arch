#!/bin/bash
set -ouex pipefail

# Runs before any apps or desktop, so pacman finds these installed instead of picking another
# package that provides the same thing (e.g. pipewire-jack, not jack2, provides "jack").

# Network
pacman -S --noconfirm \
    networkmanager

# The server flavor is headless: no audio or graphics drivers
[[ "$FLAVOR" == server ]] && exit 0

# Audio
pacman -S --noconfirm \
    pipewire \
    pipewire-pulse \
    pipewire-alsa \
    pipewire-jack \
    wireplumber

# Graphics, 64- and 32-bit. AMD and Intel are both installed, and the right driver is picked on
# each machine. VA-API (video decoding) for AMD is in mesa; Intel has its own package.
pacman -S --noconfirm \
    mesa \
    lib32-mesa \
    vulkan-radeon \
    lib32-vulkan-radeon \
    vulkan-intel \
    lib32-vulkan-intel \
    intel-media-driver
