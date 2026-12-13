#!/bin/bash
set -ouex pipefail

# CachyOS on an AMD FX-6300 and an NVIDIA GTX 1060.
#
# CPU: the FX-6300 has no AVX2, so only the generic [cachyos] repo is added. Never add the
# cachyos-v3, -v4 or -znver4 repos here: their programs crash on this CPU.
# GPU: the GTX 1060 (Pascal) is not supported by NVIDIA's drivers after the 580 series.

bash /ctx/apps/cachyos-repo.sh

# LTS kernel with its prebuilt NVIDIA 580 module, in place of Arch's kernel
pacman -S --noconfirm \
    linux-cachyos-lts \
    linux-cachyos-lts-nvidia-580xx \
    nvidia-580xx-utils \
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
# Stop the build here if the driver doesn't match the kernel
modinfo -k "$(ls /usr/lib/modules)" nvidia >/dev/null

# Suspend and resume with the NVIDIA driver
systemctl enable nvidia-suspend.service nvidia-resume.service nvidia-hibernate.service
