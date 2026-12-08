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

# Flatpaks, installed on the first boot (system_files/usr/libexec/install-flatpaks)
install -Dm644 /dev/stdin /usr/share/lyd/flatpaks <<'LIST'
net.waterfox.waterfox
it.mijorus.gearlever
LIST
