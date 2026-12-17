#!/bin/bash
set -ouex pipefail

# Configure CachyOS x86-64-v3 repositories for the Kaby Lake and newer target.
# Keep generic x86_64 packages enabled for packages not published in the v3 repos.

# CachyOS repo and signing key, as in https://github.com/CachyOS/docker
pacman-key --init
pacman-key --recv-keys F3B607488DB35A47 --keyserver keyserver.ubuntu.com
pacman-key --lsign-key F3B607488DB35A47

# CachyOS's pacman cuts off the network for install hooks, which the build container doesn't
# allow: it then skips every hook (depmod among them) and still reports success.
sed -i 's|^\[options\]|[options]\nDisableSandboxNetwork|' /etc/pacman.conf
grep -q '^DisableSandboxNetwork' /etc/pacman.conf

# Pin the target architecture instead of using auto-detection: CI runners may support v4,
# but this image must remain safe for the Kaby Lake x86-64-v3 target.
if grep -Eq '^[[:space:]]*#?[[:space:]]*Architecture[[:space:]]*=' /etc/pacman.conf; then
    sed -i -E 's|^[[:space:]]*#?[[:space:]]*Architecture[[:space:]]*=.*|Architecture = x86_64 x86_64_v3|' /etc/pacman.conf
else
    sed -i '/^\[options\]/a Architecture = x86_64 x86_64_v3' /etc/pacman.conf
fi
grep -Fxq 'Architecture = x86_64 x86_64_v3' /etc/pacman.conf

# Bootstrap the CachyOS keyring and both mirror lists from the generic repository.
add_generic_repo() {
    sed -i "s|^\[core\]|[cachyos]\nServer = https://mirror.cachyos.org/repo/\$arch/\$repo\n\n[core]|" "$1"
}
cp /etc/pacman.conf /tmp/pacman.conf
add_generic_repo /tmp/pacman.conf
pacman --config /tmp/pacman.conf -Sy --noconfirm \
    cachyos-keyring cachyos-mirrorlist cachyos-v3-mirrorlist cachyos-hooks

# Put the optimized repositories before Arch's core/extra repositories. Retain the generic
# CachyOS repository as a fallback for packages not built for x86-64-v3.
add_cachyos_repos() {
    sed -i '/^\[core\]/i\
[cachyos-v3]\
Include = /etc/pacman.d/cachyos-v3-mirrorlist\
\
[cachyos-core-v3]\
Include = /etc/pacman.d/cachyos-v3-mirrorlist\
\
[cachyos-extra-v3]\
Include = /etc/pacman.d/cachyos-v3-mirrorlist\
\
[cachyos]\
Include = /etc/pacman.d/cachyos-mirrorlist\
' "$1"
}
add_cachyos_repos /etc/pacman.conf
grep -q '^\[cachyos-v3\]' /etc/pacman.conf
grep -q '^\[cachyos-core-v3\]' /etc/pacman.conf
grep -q '^\[cachyos-extra-v3\]' /etc/pacman.conf
grep -q '^Architecture = x86_64 x86_64_v3$' /etc/pacman.conf

pacman -Syyu --noconfirm
