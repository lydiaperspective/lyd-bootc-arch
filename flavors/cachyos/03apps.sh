#!/bin/bash
set -ouex pipefail

# Browser and gaming. cachyos-gaming-meta is left out: its Wine installs to /opt, which this
# image throws away.
pacman -S --noconfirm --needed \
    steam \
    gamemode \
    lib32-gamemode \
    gamescope \
    pyside6
    
# Install Flatpaks
flatpak install flathub --noninteractive --assumeyes \
    net.waterfox.waterfox \
    it.mijorus.gearlever


# Anything installed to /opt would silently be missing from the finished image
if [[ -n "$(ls -A /opt 2>/dev/null)" ]]; then
    echo "Packages installed files to /opt, which finish/03cleanup.sh removes:" >&2
    ls -A /opt >&2
    exit 1
fi
