#!/bin/bash
set -ouex pipefail

# CachyOS on an Intel Kaby Lake Core i5-7600 / i7-7700-class CPU and an NVIDIA GTX 1060.
#
# The image targets x86-64-v3 (including AVX2) rather than v4. Do not enable the v4 or
# Zen-specific repositories: the target CPU must remain compatible with x86-64-v3.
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
