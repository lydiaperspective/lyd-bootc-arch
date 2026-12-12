#!/bin/bash
set -euo pipefail

# Discover's PackageKit backend rejects all /run/ostree-booted systems by default.
# Rebuild the exact Arch-packaged Discover release with a narrow exception for bootc,
# then install FyraLabs' PackageKit backend as PackageKit's only system backend.
build_root="$(mktemp -d /tmp/lyd-bootc-discover.XXXXXX)"
trap 'rm -rf "$build_root"' EXIT

pacman -S --noconfirm --needed \
    git \
    cmake \
    extra-cmake-modules \
    meson \
    ninja \
    packagekit \
    packagekit-qt6

# Build the bootc PackageKit backend from a pinned, signed upstream commit.
packagekit_src="$build_root/PackageKit-bootc"
git clone --recurse-submodules https://github.com/FyraLabs/PackageKit-bootc.git "$packagekit_src"
git -C "$packagekit_src" checkout --detach 7d82505b94ae5fc3388ef780520ca07dc9bdb994
git -C "$packagekit_src" submodule update --init --recursive

# Fix a whitespace typo in the upstream Meson GLib minimum-version constraint.
sed -i 's/>=2\. 54\.0/>=2.54.0/' "$packagekit_src/meson.build"
# Pass both directories explicitly: Meson otherwise treats the build directory as
# the source tree when this script is invoked from the image build's working directory.
meson setup "$packagekit_src/build" "$packagekit_src" --prefix=/usr --libdir=lib
meson compile -C "$packagekit_src/build"
meson install -C "$packagekit_src/build"

# Rebuild the same Discover release as the Arch package, avoiding a mismatched
# plugin ABI or a newer development build.
discover_version="$(pacman -Q discover | awk '{print $2}' | sed -E 's/-[0-9]+$//')"
discover_src="$build_root/discover"
git clone --depth 1 --branch "v${discover_version}" https://github.com/KDE/discover.git "$discover_src"
patch -d "$discover_src" -p1 < /ctx/patches/discover-bootc.patch
# CMake uses ECM_SOURCE_UNDER_VERSION_CONTROL to randomize plugin IIDs in git checkouts.
# Remove checkout metadata so this build keeps the stable IID expected by Arch-installed plugins.
rm -rf "$discover_src/.git"

cmake -S "$discover_src" -B "$discover_src/build" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DBUILD_TESTING=OFF
cmake --build "$discover_src/build" --parallel "$(nproc)"
cmake --install "$discover_src/build"

# Use the bootc backend exclusively. Discover's Flatpak backend remains available
# for apps; PackageKit represents the OS image, not mutable Arch packages.
install -d -m755 /etc/PackageKit
cat > /etc/PackageKit/PackageKit.conf <<'EOF'
[Daemon]
DefaultBackend=bootc
EOF

# Arch's packagekit package also ships the ALPM backend. Remove it so a missing
# or misconfigured bootc backend can never silently expose mutable Arch packages.
rm -f /usr/lib/packagekit-backend/libpk_backend_alpm.so

# Fail the image build if the bootc integration is incomplete or ALPM is still enabled.
test -s /usr/lib/packagekit-backend/libpk_backend_bootc.so
test -x /usr/share/PackageKit/helpers/bootc/bootcBackend.py
find /usr/lib -type f -name packagekit-backend.so -print -quit | grep -q .
grep -Eq '^[[:space:]]*DefaultBackend=bootc[[:space:]]*$' /etc/PackageKit/PackageKit.conf
test ! -e /usr/lib/packagekit-backend/libpk_backend_alpm.so
