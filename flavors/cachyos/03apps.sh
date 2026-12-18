#!/bin/bash
set -ouex pipefail

# Browser and gaming. cachyos-gaming-meta is left out: its Wine installs to /opt, which this
# image throws away.
pacman -S --noconfirm --needed \
    steam \
    gamemode \
    lib32-gamemode \
    gamescope \
    pyside6 \
    sunshine \
    opencode

# Sunshine is installed in the image; `lyd setup sunshine` enables its user service and firewall.
install -Dm755 /ctx/flavor/setup-sunshine /usr/libexec/lyd/setup-sunshine

# Install this flavor's Flatpak manifest; the first-boot service installs it.
install -Dm644 /ctx/flavor/flatpaks.txt /usr/share/lyd/flatpaks

# Anything installed to /opt would silently be missing from the finished image
if [[ -n "$(ls -A /opt 2>/dev/null)" ]]; then
    echo "Packages installed files to /opt, which finish/03cleanup.sh removes:" >&2
    ls -A /opt >&2
    exit 1
fi
