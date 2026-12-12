#!/bin/bash
set -ouex pipefail

# cachyos-settings ships its own copies of these two files from system_files/
rm /usr/lib/systemd/zram-generator.conf /usr/lib/modules-load.d/ntsync.conf

# The image-wide virtual-keyboard config is unowned, while cachyos-handheld
# provides its own KWin defaults at the same path. Let the package install its
# file first, then reapply the keyboard settings after Plasma is installed.
rm -f /etc/xdg/kwinrc

# Game Mode: Steam's Deck client in gamescope, started by cachyos-handheld's autologin
pacman -S --noconfirm --needed \
    cachyos-handheld \
    cachyos-settings

# CachyOS Handheld installs a pacman hook that aborts every PackageKit install.
# This image uses PackageKit only with the bootc backend; bootc-discover.sh removes
# the unsafe ALPM backend before the image is finished, so the Handheld block no
# longer applies. Remove only that specific hook, leaving the other handheld hooks.
rm -f /usr/share/libalpm/hooks/blocked-packages.hook

# Steam Deck hardware: fan, speakers, power button, TDP and GPU controls, OLED correction
pacman -S --noconfirm --needed \
    jupiter-fan-control \
    steamdeck-dsp \
    steamos-manager \
    steamos-powerbuttond \
    galileo-mura

# Desktop Mode: Plasma
pacman -S --noconfirm --needed \
    ark \
    bluedevil \
    dolphin \
    gwenview \
    kate \
    kde-gtk-config \
    breeze-gtk \
    konsole \
    kscreen \
    kwallet-pam \
    plasma-desktop \
    plasma-keyboard \
    plasma-nm \
    plasma-pa \
    plasma-systemmonitor \
    powerdevil \
    power-profiles-daemon \
    spectacle \
    xdg-desktop-portal-kde \
    bluez \
    bluez-utils \
    noto-fonts-cjk \
    ttf-liberation \
    discover \
    packagekit \
    packagekit-qt6 \
    flatpak-kcm \
    xorg-xdpyinfo

# Configure Discover to show bootc image updates, never mutable Arch packages.
bash /ctx/apps/bootc-discover.sh

# Install the SteamOS-style Nested Desktop launcher and its resolution-detection dependency.
install -Dm755 /ctx/apps/steamos-nested-desktop.sh /usr/bin/steamos-nested-desktop

# The normal desktop entry is available in Desktop Mode; the Steam-specific entry is
# kept in Steam's application directory for Game Mode. These shortcuts are Deck-only.
install -Dm644 /ctx/apps/steamos-nested-desktop.desktop /usr/share/applications/steamos-nested-desktop.desktop
install -Dm644 /ctx/apps/steamos-nested-desktop-steam.desktop /usr/share/applications/steam/steamos-nested-desktop/steamos-nested-desktop.desktop

# Keep CachyOS's KWin defaults while enabling the Deck's virtual keyboard.
kwriteconfig6 --file /etc/xdg/kwinrc --group Wayland --key InputMethod /usr/share/applications/org.kde.plasma.keyboard.desktop
kwriteconfig6 --file /etc/xdg/kwinrc --group Wayland --key VirtualKeyboardEnabled true

# Install the Deck-only Flatpaks. flatpak-setup.timer installs these after first boot.
install -Dm644 /ctx/flavor/flatpaks.txt /usr/share/lyd/flatpaks

# Install the shared bootc updater and KDE application-menu shortcut.
install -Dm755 /usr/share/lyd/bootc-upgrade /usr/libexec/lyd-bootc-upgrade
install -Dm644 /usr/share/lyd/bootc-upgrade.desktop /usr/share/applications/lyd-bootc-upgrade.desktop

# CachyOS defaults: fish as the shell for new users
sed -i 's|^SHELL=.*|SHELL=/usr/bin/fish|' /etc/default/useradd

# wireplumber-sysconf copies steamdeck-dsp's profile for this model (Jupiter or Galileo) to
# /run/wireplumber on every boot, which /etc/wireplumber links to. The profile holds the audio
# routing and the microphone filter, plus the speaker tuning (EQ and gain) on the OLED. SteamOS
# enables it, but neither the package nor CachyOS's chwd does.
systemctl enable \
    plasmalogin.service \
    bluetooth.service \
    jupiter-fan-control.service \
    steamos-manager.service \
    power-profiles-daemon.service \
    wireplumber-sysconf.service
