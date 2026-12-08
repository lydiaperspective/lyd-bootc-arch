#!/bin/bash
set -ouex pipefail

# Graphical apps from the Arch repos. After the desktop, so pacman uses what it already has
# instead of picking something else.
pacman -S --noconfirm \
    steam \
    gamemode \
    lib32-gamemode \
    gamescope \
    pyside6

# Install Flatpaks
flatpak install flathub --noninteractive --assumeyes \
    net.waterfox.waterfox \
    it.mijorus.gearlever
    
    
