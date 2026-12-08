#!/bin/bash
set -ouex pipefail

# Graphical apps from the Arch repos. After the desktop, so pacman uses what it already has
# instead of picking something else.
pacman -S --noconfirm \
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
