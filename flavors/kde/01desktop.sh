#!/bin/bash
set -ouex pipefail

# Minimal Plasma, hand-picked: shell, settings, terminal, file manager
pacman -S --noconfirm \
    plasma-desktop \
    plasma-login-manager \
    systemsettings \
    konsole \
    dolphin \
    kscreen \
    plasma-pa \
    plasma-nm \
    powerdevil \
    kde-gtk-config \
    breeze-gtk \
    xdg-desktop-portal-kde \
    kwallet-pam \
    polkit-kde-agent \
    plasma-browser-integration \
    discover \
    packagekit \
    packagekit-qt6 \
    tuned \
    tuned-ppd \
    partitionmanager \
    solaar \
    bup \
    rsync \
    kup \
    flatpak-kcm

# Add Discover's bootc image-update backend.
bash /ctx/apps/bootc-discover.sh

# Bluetooth, with its System Settings page and tray applet
pacman -S --noconfirm \
    bluez \
    bluez-utils \
    bluedevil
systemctl enable bluetooth.service

# tuned-ppd provides the power profiles in Plasma
systemctl enable tuned.service tuned-ppd.service

# Login screen
systemctl enable plasmalogin.service

# Install the shared bootc updater and KDE application-menu shortcut.
install -Dm755 /usr/share/lyd/bootc-upgrade /usr/libexec/lyd-bootc-upgrade
install -Dm644 /usr/share/lyd/bootc-upgrade.desktop /usr/share/applications/lyd-bootc-upgrade.desktop

# Remove the Baloo file indexer. The baloo package itself stays (Dolphin and Plasma link
# against its library), but its indexer daemon goes. Same as removing kf6-baloo-file on Fedora.
rm -f /usr/lib/kf6/baloo_file \
      /usr/lib/kf6/baloo_file_extractor \
      /usr/lib/kf6/baloo_idle_monitor \
      /etc/xdg/autostart/baloo_file.desktop \
      /usr/lib/systemd/user/kde-baloo.service \
      /usr/lib/systemd/user/kde-baloo-idle-monitor.service \
      /usr/share/dbus-1/services/org.kde.baloo.service \
      /usr/share/dbus-1/services/org.kde.baloo_idle_monitor.service
# ...and switch indexing off, so System Settings > Search shows it as off
install -Dm644 /dev/stdin /etc/xdg/baloofilerc <<'EOF'
[Basic Settings]
Indexing-Enabled=false
EOF

# KDE applications
pacman -S --noconfirm \
    gwenview \
    kcalc \
    ark \
    kate \
    spectacle \
    tesseract-data-eng \
    tesseract-data-swe 
