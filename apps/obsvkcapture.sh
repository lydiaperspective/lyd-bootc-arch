#!/bin/bash
set -ouex pipefail

# obs-vkcapture (OBS game capture for Vulkan/OpenGL games) and its 32-bit hook, built from the
# AUR. Exception to "AUR last": it isn't in the Arch repos and its AUR maintainers are trusted.
# The PKGBUILD is fetched fresh each build, so the daily build follows new releases.
# base-devel and git are already in the image.

# makepkg refuses to run as root: use a temporary system user that may only run pacman
useradd -r -m -d /tmp/aur builder
echo 'builder ALL=(root) NOPASSWD: /usr/bin/pacman' > /etc/sudoers.d/90-builder

cd /tmp/aur
sudo -u builder git clone --depth 1 https://aur.archlinux.org/obs-vkcapture.git
cd obs-vkcapture
# --syncdeps installs the build dependencies, --rmdeps removes them again after the build
sudo -u builder makepkg --syncdeps --rmdeps --noconfirm

# Install obs-vkcapture and lib32-obs-vkcapture, not the -debug packages makepkg also builds
rm -f ./*-debug-*.pkg.tar.zst
pacman -U --noconfirm ./*.pkg.tar.zst

# Clean up the builder user
cd /
rm /etc/sudoers.d/90-builder
userdel -r builder
