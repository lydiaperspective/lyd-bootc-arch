#!/bin/bash
set -ouex pipefail

# CachyOS Handheld for the Steam Deck (LCD "Jupiter" and OLED "Galileo"). Packages follow
# https://github.com/CachyOS/CachyOS-Handheld and the Steam Deck profile in
# https://github.com/CachyOS/chwd, which the image can't run for itself.

bash /ctx/apps/cachyos-repo.sh

# The handheld kernel, in place of Arch's
pacman -S --noconfirm linux-cachyos-deckify
pacman -Rn --noconfirm linux

# The initramfs step expects exactly one kernel in /usr/lib/modules
for dir in /usr/lib/modules/*/; do
    [[ -e "$dir/vmlinuz" ]] || rm -rf "$dir"
done
