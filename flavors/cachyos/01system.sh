#!/bin/bash
set -ouex pipefail

# CachyOS on an AMD FX-6300 and an NVIDIA GTX 1060.
#
# CPU: the FX-6300 has no AVX2, so only the generic [cachyos] repo is added. Never add the
# cachyos-v3, -v4 or -znver4 repos here: their programs crash on this CPU.
# GPU: the GTX 1060 (Pascal) is not supported by NVIDIA's drivers after the 580 series.

# CachyOS repo and signing key, as in https://github.com/CachyOS/docker
pacman-key --init
pacman-key --recv-keys F3B607488DB35A47 --keyserver keyserver.ubuntu.com
pacman-key --lsign-key F3B607488DB35A47

# CachyOS's pacman cuts off the network for install hooks, which the build container doesn't
# allow: it then skips every hook (depmod among them) and still reports success
sed -i 's|^\[options\]|[options]\nDisableSandboxNetwork|' /etc/pacman.conf
grep -q '^DisableSandboxNetwork' /etc/pacman.conf

# [cachyos] goes above [core], so its packages win over Arch's. The first install uses one mirror
# directly: it brings the mirrorlist that the permanent entry includes
add_repo() { sed -i "s|^\[core\]|[cachyos]\n$1\n\n[core]|" "$2"; }
cp /etc/pacman.conf /tmp/pacman.conf
add_repo 'Server = https://cdn77.cachyos.org/repo/$arch/$repo' /tmp/pacman.conf
pacman --config /tmp/pacman.conf -Sy --noconfirm cachyos-keyring cachyos-mirrorlist cachyos-hooks
add_repo 'Include = /etc/pacman.d/cachyos-mirrorlist' /etc/pacman.conf
grep -q '^\[cachyos\]' /etc/pacman.conf
pacman -Syu --noconfirm

# LTS kernel with its prebuilt NVIDIA 580 module, in place of Arch's kernel
pacman -S --noconfirm \
    linux-cachyos-lts \
    linux-cachyos-lts-nvidia-580xx \
    nvidia-580xx-utils \
    lib32-nvidia-580xx-utils \
    nvidia-580xx-settings \
    opencl-nvidia-580xx \
    libva-nvidia-driver \
    egl-wayland
pacman -Rn --noconfirm linux

# The initramfs step expects exactly one kernel in /usr/lib/modules
for dir in /usr/lib/modules/*/; do
    [[ -e "$dir/vmlinuz" ]] || rm -rf "$dir"
done
# Stop the build here if the driver doesn't match the kernel
modinfo -k "$(ls /usr/lib/modules)" nvidia >/dev/null

# Suspend and resume with the NVIDIA driver
systemctl enable nvidia-suspend.service nvidia-resume.service nvidia-hibernate.service
