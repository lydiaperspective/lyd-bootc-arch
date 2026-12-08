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
    
# Flatpaks, installed on the first boot (system_files/usr/libexec/install-flatpaks)
install -Dm644 /dev/stdin /usr/share/lyd/flatpaks <<'LIST'
net.waterfox.waterfox
it.mijorus.gearlever
org.kde.haruna
com.notesnook.Notesnook
com.discordapp.Discord
org.localsend.localsend_app
org.kde.skanpage
org.kde.kamoso
org.kde.krdc
com.github.zocker_160.SyncThingy
org.kde.filelight
com.github.marhkb.Pods
com.ranfdev.DistroShelf
io.github.plrigaux.sysd-manager
org.fedoraproject.MediaWriter
com.spotify.Client
org.kde.kdenlive
org.kde.krita
org.onlyoffice.desktopeditors
com.github.jeromerobert.pdfarranger
org.gnome.Logs
LIST

# Anything installed to /opt would silently be missing from the finished image
if [[ -n "$(ls -A /opt 2>/dev/null)" ]]; then
    echo "Packages installed files to /opt, which finish/03cleanup.sh removes:" >&2
    ls -A /opt >&2
    exit 1
fi
