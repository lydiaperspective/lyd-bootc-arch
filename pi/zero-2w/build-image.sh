#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="${WORK_DIR:-$ROOT_DIR/.build}"
ROOTFS="$ROOT_DIR/rootfs"
IMAGE="$WORK_DIR/lyd-pi-zero-2w.img"
ROOT_MNT="$WORK_DIR/mnt-root"
FW_MNT="$WORK_DIR/mnt-firmware"
BOOT_MNT="$ROOT_MNT/boot"
LOCAL_IMAGE="localhost/lyd-pi-zero-2w:latest"
PUBLISH_IMAGE="${PUBLISH_IMAGE:-false}"
REMOTE_IMAGE="${REMOTE_IMAGE:-ghcr.io/lydiaperspective/lyd-pi-zero-2w:latest}"
IMAGE_SIZE="${IMAGE_SIZE:-8G}"
LOOPDEV=""

cleanup() {
  set +e
  mountpoint -q "$FW_MNT" && umount "$FW_MNT"
  mountpoint -q "$BOOT_MNT" && umount "$BOOT_MNT"
  mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT"
  [[ -n "$LOOPDEV" ]] && losetup -d "$LOOPDEV"
}
trap cleanup EXIT

if [[ "$(uname -m)" != "aarch64" && "$(uname -m)" != "arm64" ]]; then
  echo "Build this image on a native ARM64 host; cross-architecture builds are not supported." >&2
  exit 1
fi
for command in curl gpg bsdtar podman parted losetup mkfs.vfat mkfs.ext4 xz sha256sum; do
  command -v "$command" >/dev/null || { echo "Missing required command: $command" >&2; exit 1; }
done
mkdir -p "$WORK_DIR" "$ROOT_MNT" "$FW_MNT"
if [[ ! -d "$ROOTFS" || -z "$(find "$ROOTFS" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]]; then
  echo "Downloading and verifying the official Arch Linux ARM AArch64 root filesystem..."
  TARBALL="$WORK_DIR/ArchLinuxARM-rpi-aarch64-latest.tar.gz"
  SIGNATURE="$TARBALL.sig"
  GNUPGHOME="$WORK_DIR/gnupg"
  mkdir -p "$GNUPGHOME"
  chmod 0700 "$GNUPGHOME"
  curl --fail --location --retry 3 --output "$TARBALL" \
    http://os.archlinuxarm.org/os/ArchLinuxARM-rpi-aarch64-latest.tar.gz
  curl --fail --location --retry 3 --output "$SIGNATURE" \
    http://os.archlinuxarm.org/os/ArchLinuxARM-rpi-aarch64-latest.tar.gz.sig
  gpg --homedir "$GNUPGHOME" --batch --import "$ROOT_DIR/archlinuxarm-builder-signing-key.asc"
  FINGERPRINT="$(gpg --homedir "$GNUPGHOME" --with-colons --list-keys | awk -F: '$1 == "fpr" { print $10; exit }')"
  [[ "$FINGERPRINT" == "68B3537F39A313B3E574D06777193F152BDBE6A6" ]] || {
    echo "Unexpected Arch Linux ARM signing-key fingerprint: $FINGERPRINT" >&2
    exit 1
  }
  gpg --homedir "$GNUPGHOME" --batch --verify "$SIGNATURE" "$TARBALL"
  rm -rf "$ROOTFS"
  mkdir -p "$ROOTFS"
  bsdtar -xpf "$TARBALL" -C "$ROOTFS"
fi

echo "Building the Arch Linux ARM bootc OCI image..."
podman build --network=host --arch arm64 -t "$LOCAL_IMAGE" -f "$ROOT_DIR/Containerfile" "$ROOT_DIR"

IMAGE_REF="$LOCAL_IMAGE"
if [[ "$PUBLISH_IMAGE" == "true" ]]; then
  [[ -n "${GITHUB_TOKEN:-}" && -n "${GITHUB_ACTOR:-}" ]] || {
    echo "GITHUB_TOKEN and GITHUB_ACTOR are required to publish the OCI image." >&2
    exit 1
  }
  printf '%s' "$GITHUB_TOKEN" | podman login ghcr.io --username "$GITHUB_ACTOR" --password-stdin
  podman tag "$LOCAL_IMAGE" "$REMOTE_IMAGE"
  IMAGE_REF="$REMOTE_IMAGE"
fi

echo "Creating the SD-card image..."
rm -f "$IMAGE"
truncate -s "$IMAGE_SIZE" "$IMAGE"
parted --script "$IMAGE" \
  mklabel msdos \
  mkpart primary fat32 4MiB 260MiB \
  mkpart primary ext4 260MiB 1284MiB \
  mkpart primary ext4 1284MiB 100%

LOOPDEV="$(losetup --find --show --partscan "$IMAGE")"
udevadm settle
for _ in {1..30}; do
  [[ -b "${LOOPDEV}p1" && -b "${LOOPDEV}p2" && -b "${LOOPDEV}p3" ]] && break
  sleep 1
done
[[ -b "${LOOPDEV}p3" ]] || { echo "Partition devices did not appear for $LOOPDEV" >&2; exit 1; }

mkfs.vfat -F 32 -n CIDATA "${LOOPDEV}p1"
mkfs.ext4 -F -L boot "${LOOPDEV}p2"
mkfs.ext4 -F -L root "${LOOPDEV}p3"
mount "${LOOPDEV}p3" "$ROOT_MNT"
mkdir -p "$BOOT_MNT"
mount "${LOOPDEV}p2" "$BOOT_MNT"

echo "Installing the bootc deployment..."
podman run --rm --privileged --pid=host --security-opt label=type:unconfined_t \
  -v /var/lib/containers:/var/lib/containers \
  -v /dev:/dev \
  -v "$ROOT_MNT:/target" \
  "$IMAGE_REF" \
  bootc install to-filesystem \
    --bootloader none \
    --generic-image \
    --skip-fetch-check \
    --target-imgref "$IMAGE_REF" \
    /target

echo "Seeding the Raspberry Pi firmware and first-boot configuration..."
mount "${LOOPDEV}p1" "$FW_MNT"
DEPLOY_DIR="$(find "$ROOT_MNT/ostree/deploy/default/deploy" -mindepth 1 -maxdepth 1 -type d -name '*.0' -print -quit)"
[[ -n "$DEPLOY_DIR" ]] || { echo "Could not find the initial OSTree deployment." >&2; exit 1; }
[[ -d "$DEPLOY_DIR/usr/lib/ostree-boot" ]] || { echo "Missing VideoCore firmware in the deployment." >&2; exit 1; }
cp -a --no-preserve=links "$DEPLOY_DIR/usr/lib/ostree-boot/." "$FW_MNT/"
install -m 0644 "$ROOT_DIR/user-data" "$FW_MNT/user-data"
install -m 0644 "$ROOT_DIR/meta-data" "$FW_MNT/meta-data"
install -m 0644 "$ROOT_DIR/wpa_supplicant.conf.example" "$FW_MNT/wpa_supplicant.conf.example"
cat > "$FW_MNT/config-bootc-common.txt" <<'EOF'
# Lyd Pi Zero 2 W board defaults. Add device-specific firmware settings here.
enable_uart=1
EOF
sync
umount "$FW_MNT"

echo "Synchronizing the native Pi firmware boot entries..."
podman run --rm --privileged --pid=host --security-opt label=type:unconfined_t \
  -v /dev:/dev \
  -v "$ROOT_MNT:/sysroot" \
  -v "$BOOT_MNT:/boot" \
  --entrypoint /bin/bash \
  "$IMAGE_REF" -ec 'rpi-bootc-bootloader version && rpi-bootc-bootloader sync'

sync
umount "$BOOT_MNT"
umount "$ROOT_MNT"
losetup -d "$LOOPDEV"
LOOPDEV=""

if [[ "$PUBLISH_IMAGE" == "true" ]]; then
  VERSIONED_IMAGE="${REMOTE_IMAGE%:latest}:$(date -u +%Y%m%d)-${GITHUB_SHA:0:7}"
  podman tag "$REMOTE_IMAGE" "$VERSIONED_IMAGE"
  podman push "$REMOTE_IMAGE"
  podman push "$VERSIONED_IMAGE"
fi

echo "Compressing the raw SD-card image..."
xz --threads=0 --compress --keep -- "$IMAGE"
sha256sum "$IMAGE.xz" > "$IMAGE.xz.sha256"
ls -lh "$IMAGE.xz" "$IMAGE.xz.sha256"
