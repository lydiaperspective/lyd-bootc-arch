#!/bin/bash
set -ouex pipefail

# CachyOS on an AMD FX-6300 and an NVIDIA GTX 1060.
#
# CPU: the FX-6300 has no AVX2, so only the generic [cachyos] repo is added. Never add the
# cachyos-v3, -v4 or -znver4 repos here: their programs crash on this CPU.
# GPU: the GTX 1060 (Pascal) is supported by NVIDIA's 580xx legacy driver series.

bash /ctx/apps/cachyos-repo.sh

# Use the generic LTS kernel and build the 580xx legacy module with DKMS.
# CachyOS currently updates the 580xx user-space driver independently of its prebuilt
# LTS kernel module; the prebuilt module can therefore require an older exact utils
# version than the repository currently publishes. DKMS avoids that split-package
# version lock while keeping the LTS kernel.
pacman -S --noconfirm \
    dkms \
    linux-cachyos-lts \
    linux-cachyos-lts-headers \
    nvidia-580xx-dkms \
    lib32-nvidia-580xx-utils \
    nvidia-580xx-settings \
    nvidia-container-toolkit \
    opencl-nvidia-580xx \
    libva-nvidia-driver \
    egl-wayland
pacman -Rn --noconfirm linux

# The initramfs step expects exactly one kernel in /usr/lib/modules
for dir in /usr/lib/modules/*/; do
    [[ -e "$dir/vmlinuz" ]] || rm -rf "$dir"
done
# Stop the build here if DKMS did not produce a module for the installed kernel.
modinfo -k "$(ls /usr/lib/modules)" nvidia >/dev/null

# Suspend and resume with the NVIDIA driver
systemctl enable nvidia-suspend.service nvidia-resume.service nvidia-hibernate.service
