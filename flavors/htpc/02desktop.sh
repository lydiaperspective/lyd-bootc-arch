#!/bin/bash
set -ouex pipefail

# TV-first desktop: Plasma Bigscreen, selected by default in Plasma Login Manager.
pacman -S --noconfirm \
    plasma-bigscreen \
    plasma-login-manager \
    plasma-keyboard \
    plasma-nm \
    plasma-pa \
    systemsettings \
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
    ttf-liberation \
    libva-intel-driver \
    libva-utils

# Install the Lyd bootc updater and its application-menu shortcut.
install -Dm755 /usr/share/lyd/bootc-upgrade /usr/libexec/lyd-bootc-upgrade
install -Dm644 /usr/share/lyd/bootc-upgrade.desktop /usr/share/applications/lyd-bootc-upgrade.desktop

# Bigscreen's own audio UI only lists active sinks, so ship a launcher for the full KDE audio
# settings (card profiles, e.g. HDMI/DisplayPort output) that shows up in the Bigscreen app list.
install -Dm644 /ctx/flavor/lyd-audio-settings.desktop /usr/share/applications/lyd-audio-settings.desktop
test -x /usr/bin/systemsettings

# Fail the build if Arch changes the Bigscreen session entry or package contents.
test -f /usr/share/wayland-sessions/plasma-bigscreen-wayland.desktop
test -x /usr/bin/plasma-keyboard
test -f /usr/share/applications/org.kde.plasma.keyboard.desktop

# The login screen preselects Bigscreen; users can still choose another installed session.
test -f /etc/plasmalogin.conf.d/10-htpc-bigscreen.conf

systemctl enable \
    plasmalogin.service \
    bluetooth.service
