#!/bin/bash
set -ouex pipefail

# Adds CachyOS's generic x86-64 repo, for the flavors based on it.

# CachyOS repo and signing key, as in https://github.com/CachyOS/docker
pacman-key --init
pacman-key --recv-keys F3B607488DB35A47 --keyserver keyserver.ubuntu.com
pacman-key --lsign-key F3B607488DB35A47

# CachyOS's pacman cuts off the network for install hooks, which the build container doesn't
# allow: it then skips every hook (depmod among them) and still reports success.
sed -i 's|^\[options\]|[options]\nDisableSandboxNetwork|' /etc/pacman.conf
grep -q '^DisableSandboxNetwork' /etc/pacman.conf

# Use one current official mirror for both repository metadata and package downloads. Mixing
# mirror snapshots caused the kernel module and its exact-version NVIDIA utilities to diverge.
add_repo() { sed -i "s|^\[core\]|[cachyos]\n$1\n\n[core]|" "$2"; }
cp /etc/pacman.conf /tmp/pacman.conf
add_repo 'Server = https://mirror.cachyos.org/repo/$arch/$repo' /tmp/pacman.conf
pacman --config /tmp/pacman.conf -Sy --noconfirm cachyos-keyring cachyos-mirrorlist cachyos-hooks
add_repo 'Server = https://mirror.cachyos.org/repo/$arch/$repo' /etc/pacman.conf
grep -q '^\[cachyos\]' /etc/pacman.conf
pacman -Syyu --noconfirm
