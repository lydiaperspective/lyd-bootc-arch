#!/bin/bash
set -ouex pipefail

# obs-vkcapture (OBS game capture for Vulkan/OpenGL games) and its 32-bit hook, built from the
# AUR. Exception to "AUR last": it isn't in the Arch repos and its AUR maintainers are trusted.
# The PKGBUILD is fetched fresh each build, so the daily build follows new releases.
# base-devel and git are already in the image.
bash /ctx/apps/makepkg.sh https://aur.archlinux.org/obs-vkcapture.git .
