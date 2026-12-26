#!/bin/bash
set -ouex pipefail

# CLI tools
pacman -S --noconfirm \
    flatpak \
    tailscale \
    fastfetch \
    toolbox \
    just \
    tmux \
    github-cli \
    traceroute \
    nmap \
    htop \
    btop \
    jre-openjdk \
    gdu \
    fish \
    lolcat \
    cowsay \
    cmatrix \
    jq \
    shellcheck \
    7zip \
    unrar \
    git \
    rsync \
    less \
    man-db \
    man-pages \
    nano \
    wget \
    unzip \
    unarchiver \
    zip \
    tree \
    bc \
    time \
    bash-completion \
    fzf \
    bind \
    whois \
    openbsd-netcat \
    mtr \
    ethtool \
    smartmontools \
    usbutils \
    usb_modeswitch \
    nvme-cli \
    exfatprogs \
    sshfs \
    cifs-utils \
    efibootmgr \
    compsize \
    wl-clipboard \
    alsa-utils \
    imagemagick \
    podman \
    podman-compose \
    distrobox \
    nano

# Performance overlay for games
if [[ "$FLAVOR" != server ]]; then
    pacman -S --noconfirm mangohud lib32-mangohud
fi
bash /ctx/apps/makepkg.sh https://github.com/sleepyoh/bootfetch packaging/arch
