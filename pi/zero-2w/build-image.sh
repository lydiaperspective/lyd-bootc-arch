#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="${WORK_DIR:-$PWD/pi-build}"
ROOTFS="$WORK_DIR/rootfs"
IMAGE="$WORK_DIR/lyd-pi-zero-2w.img"
BOOT_MNT="$WORK_DIR/mnt-boot"
ROOT_MNT="$WORK_DIR/mnt-root"
ROOTFS_URL="https://os.archlinuxarm.org/os/ArchLinuxARM-rpi-aarch64-latest.tar.gz"
IMAGE_SIZE="${IMAGE_SIZE:-8G}"
BOOT_SIZE_MIB=256
LOOPDEV=""

unmount_chroot() {
    for name in run sys proc dev; do
        sudo umount -R "$ROOTFS/$name" 2>/dev/null || true
    done
}

cleanup() {
    set +e
    unmount_chroot
    mountpoint -q "$BOOT_MNT" && sudo umount "$BOOT_MNT"
    mountpoint -q "$ROOT_MNT" && sudo umount "$ROOT_MNT"
    if [[ -n "$LOOPDEV" ]]; then
        sudo losetup -d "$LOOPDEV"
    fi
}
trap cleanup EXIT

mkdir -p "$WORK_DIR" "$BOOT_MNT" "$ROOT_MNT"
rm -rf "$ROOTFS" "$IMAGE"
mkdir -p "$ROOTFS"

echo "Downloading the official Arch Linux ARM Raspberry Pi AArch64 root filesystem..."
curl --fail --location --retry 3 --output "$WORK_DIR/archlinuxarm.tar.gz" "$ROOTFS_URL"
echo "Extracting root filesystem..."
sudo bsdtar -xpf "$WORK_DIR/archlinuxarm.tar.gz" -C "$ROOTFS"

echo "Configuring the ARM64 root filesystem on the native ARM64 runner..."
sudo install -d "$ROOTFS/etc/systemd/network" "$ROOTFS/etc/systemd/system" \
    "$ROOTFS/usr/local/sbin" "$ROOTFS/boot/lyd"

# The base image may point resolv.conf at systemd-resolved's runtime stub, which
# is not running inside this build chroot. Use the runner's resolver for pacman.
sudo rm -f "$ROOTFS/etc/resolv.conf"
sudo cp /etc/resolv.conf "$ROOTFS/etc/resolv.conf"

# Bind the runner's kernel interfaces into the chroot for pacman keyring and
# package scriptlets. The runner is ARM64, so no emulation is needed.
for name in dev proc sys run; do
    sudo mount --rbind "/$name" "$ROOTFS/$name"
    sudo mount --make-rslave "$ROOTFS/$name"
done

# Initialize/populate the Arch Linux ARM keyring before updating packages.
sudo chroot "$ROOTFS" /bin/bash -euc '
    pacman-key --init
    pacman-key --populate archlinuxarm
    pacman -Syu --noconfirm --needed \
        openssh wpa_supplicant avahi tailscale htop tmux jq rsync sudo
'

echo "Setting the hostname and device-specific defaults..."
echo "lyd-pi-zero-2w" | sudo tee "$ROOTFS/etc/hostname" >/dev/null
if [[ -f "$ROOTFS/etc/fstab" ]]; then
    # The Arch Linux ARM Zero 2 W instructions use mmcblk1 for the SD card.
    sudo sed -i 's/mmcblk0/mmcblk1/g' "$ROOTFS/etc/fstab"
fi

sudo tee "$ROOTFS/etc/systemd/network/25-wireless.network" >/dev/null <<'EOF'
[Match]
Name=wlan0

[Network]
DHCP=yes
IPv6AcceptRA=yes
EOF

sudo tee "$ROOTFS/usr/local/sbin/lyd-pi-wifi-setup" >/dev/null <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

source_config=/boot/lyd/wpa_supplicant.conf
target_config=/etc/wpa_supplicant/wpa_supplicant-wlan0.conf

if [[ ! -s "$source_config" ]]; then
    echo "No Wi-Fi configuration at $source_config; skipping Wi-Fi setup."
    exit 0
fi

install -D -o root -g root -m 0600 "$source_config" "$target_config"
systemctl enable --now wpa_supplicant@wlan0.service
EOF
sudo chmod 0755 "$ROOTFS/usr/local/sbin/lyd-pi-wifi-setup"

sudo tee "$ROOTFS/etc/systemd/system/lyd-pi-wifi-setup.service" >/dev/null <<'EOF'
[Unit]
Description=Apply Lyd Pi Wi-Fi configuration from the boot partition
Wants=systemd-networkd.service
After=local-fs.target systemd-networkd.service
ConditionPathExists=/boot/lyd/wpa_supplicant.conf

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/lyd-pi-wifi-setup
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

# Enable services in the target root without trying to start ARM services on the runner.
sudo chroot "$ROOTFS" systemctl enable \
    sshd.service \
    systemd-networkd.service \
    systemd-resolved.service \
    systemd-timesyncd.service \
    avahi-daemon.service \
    tailscaled.service \
    lyd-pi-wifi-setup.service

# Ensure resolv.conf follows systemd-resolved on first boot.
sudo ln -sfn /run/systemd/resolve/stub-resolv.conf "$ROOTFS/etc/resolv.conf"
unmount_chroot

# Create an 8 GiB SD-card image: FAT32 boot + ext4 root.
echo "Creating $IMAGE_SIZE SD-card image..."
fallocate -l "$IMAGE_SIZE" "$IMAGE"
sudo parted --script "$IMAGE" \
    mklabel msdos \
    mkpart primary fat32 1MiB "${BOOT_SIZE_MIB}MiB" \
    set 1 boot on \
    mkpart primary ext4 "${BOOT_SIZE_MIB}MiB" 100%

LOOPDEV="$(sudo losetup --find --show --partscan "$IMAGE")"
sudo udevadm settle
BOOT_PART="${LOOPDEV}p1"
ROOT_PART="${LOOPDEV}p2"
for _ in {1..20}; do
    [[ -b "$BOOT_PART" && -b "$ROOT_PART" ]] && break
    sleep 1
done
[[ -b "$BOOT_PART" && -b "$ROOT_PART" ]] || { echo "Partition devices did not appear." >&2; exit 1; }

sudo mkfs.vfat -F 32 -n LYDBOOT "$BOOT_PART"
sudo mkfs.ext4 -F -L LYDROOT "$ROOT_PART"
sudo mount "$ROOT_PART" "$ROOT_MNT"
sudo mount "$BOOT_PART" "$BOOT_MNT"

sudo cp -a "$ROOTFS/." "$ROOT_MNT/"
sudo cp -a "$ROOTFS/boot/." "$BOOT_MNT/"
sudo mkdir -p "$BOOT_MNT/lyd"
sudo install -m 0644 "$ROOT_DIR/wpa_supplicant.conf.example" "$BOOT_MNT/lyd/wpa_supplicant.conf.example"
sudo install -m 0644 "$ROOT_DIR/README.md" "$BOOT_MNT/lyd/README.txt"

# The root filesystem's /boot is the mountpoint for the FAT partition.
sudo find "$ROOT_MNT/boot" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +

sync
sudo umount "$BOOT_MNT" "$ROOT_MNT"
sudo losetup -d "$LOOPDEV"
LOOPDEV=""

echo "Compressing the SD-card image..."
xz --threads=0 --compress --keep "$IMAGE"
sha256sum "$IMAGE.xz" > "$IMAGE.xz.sha256"
echo "Built:"
ls -lh "$IMAGE.xz" "$IMAGE.xz.sha256"
