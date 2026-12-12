#!/bin/bash
set -ouex pipefail

# CachyOS's KDE edition. The package lists follow its installer (netinstall.yaml in
# https://github.com/CachyOS/cachyos-calamares), without the tools that install packages or
# kernels on the running system, which can't work on a read-only image.

# cachyos-settings ships its own copies of these two files from system_files/
rm /usr/lib/systemd/zram-generator.conf /usr/lib/modules-load.d/ntsync.conf

# CachyOS settings, shell setup and wallpapers
pacman -S --noconfirm --needed \
    cachyos-settings \
    cachyos-micro-settings \
    cachyos-wallpapers \
    cachyos-fish-config \
    cachyos-zsh-config

# Plasma and CachyOS's theming
pacman -S --noconfirm --needed \
    ark \
    bluedevil \
    breeze-gtk \
    cachyos-emerald-kde-theme-git \
    cachyos-kde-settings \
    cachyos-nord-kde-theme-git \
    char-white \
    dolphin \
    ffmpegthumbs \
    fwupd \
    gwenview \
    kate \
    kcalc \
    kde-gtk-config \
    kdeconnect \
    kdegraphics-thumbnailers \
    kdeplasma-addons \
    kdialog \
    kinfocenter \
    kio-admin \
    konsole \
    kscreen \
    kwallet-pam \
    kwalletmanager \
    partitionmanager \
    phonon-qt6-vlc \
    plasma-browser-integration \
    plasma-desktop \
    plasma-firewall \
    plasma-login-manager \
    plasma-nm \
    plasma-pa \
    plasma-systemmonitor \
    plasma-thunderbolt \
    powerdevil \
    spectacle \
    tesseract-data-eng \
    xsettingsd \
    discover \
    packagekit \
    packagekit-qt6 \
    flatpak-kcm \
    tuned \
    tuned-ppd \
    solaar \
    bup \
    rsync \
    kup

# Configure Discover to show bootc image updates, never mutable Arch packages.
bash /ctx/apps/bootc-discover.sh

# Common packages
pacman -S --noconfirm --needed \
    accountsservice \
    alacritty \
    bluez \
    bluez-utils \
    cantarell-fonts \
    ffmpegthumbnailer \
    gst-libav \
    gst-plugin-pipewire \
    gst-plugins-bad \
    gst-plugins-ugly \
    micro \
    noto-fonts-cjk \
    pacman-contrib \
    pavucontrol \
    ripgrep \
    ttf-dejavu \
    ttf-liberation \
    ttf-meslo-nerd \
    ufw \
    xdg-user-dirs \
    xdg-utils

# Install the shared bootc updater and KDE application-menu shortcut.
install -Dm755 /usr/share/lyd/bootc-upgrade /usr/libexec/lyd-bootc-upgrade
install -Dm644 /usr/share/lyd/bootc-upgrade.desktop /usr/share/applications/lyd-bootc-upgrade.desktop

# CachyOS defaults: fish as the shell for new users, and the firewall on
sed -i 's|^SHELL=.*|SHELL=/usr/bin/fish|' /etc/default/useradd
sed -i 's|^ENABLED=no|ENABLED=yes|' /etc/ufw/ufw.conf
# tuned-ppd provides the power profiles in Plasma (in place of power-profiles-daemon)
systemctl enable plasmalogin.service bluetooth.service ufw.service tuned.service tuned-ppd.service
