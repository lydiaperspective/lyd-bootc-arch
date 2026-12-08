#!/bin/bash
set -ouex pipefail

# cachyos-settings ships its own copies of these two files from system_files/
rm /usr/lib/systemd/zram-generator.conf /usr/lib/modules-load.d/ntsync.conf

# Game Mode: Steam's Deck client in gamescope, started by cachyos-handheld's autologin
pacman -S --noconfirm --needed \
    cachyos-handheld \
    cachyos-settings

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
    flatpak-kcm

# Install the Deck-only Flatpaks. flatpak-setup.timer installs these after first boot.
install -Dm644 /ctx/flavor/flatpaks.txt /usr/share/lyd/flatpaks

# Install the Deck-only Gamescope updater and its Steam-launchable desktop entry.
install -Dm755 /ctx/flavor/lyd-bootc-upgrade /usr/bin/lyd-bootc-upgrade
install -Dm644 /ctx/flavor/lyd-bootc-upgrade.desktop /usr/share/applications/lyd-bootc-upgrade.desktop

# CachyOS defaults: fish as the shell for new users
sed -i 's|^SHELL=.*|SHELL=/usr/bin/fish|' /etc/default/useradd

systemctl enable \
    plasmalogin.service \
    bluetooth.service \
    jupiter-fan-control.service \
    steamos-manager.service \
    power-profiles-daemon.service
