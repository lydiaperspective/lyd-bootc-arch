# Lyd Pi Zero 2 W — Arch Linux ARM bootc

Experimental headless Arch Linux ARM image for the Raspberry Pi Zero 2 W (512 MiB RAM).
Unlike the retired rootfs-only builder, this image is an OCI bootable container managed by
bootc/OSTree. Updates are delivered through the image reference configured at install time.

## Build and CI

The **Build Pi Zero 2 W** workflow runs on a native ARM64 GitHub runner. It:

1. downloads the official Arch Linux ARM Raspberry Pi AArch64 root filesystem;
2. verifies the upstream OpenPGP signature against the vendored Arch Linux ARM build key;
3. builds the bootc OCI image and checks it with `bootc container lint`;
4. installs it to an SD-card layout and synchronizes OSTree deployments to the Raspberry Pi's
   native VideoCore firmware boot partition;
5. uploads a compressed raw SD-card image and SHA-256 checksum.

The workflow has a `workflow_dispatch` trigger for manual builds. A successful main-branch
run also publishes `ghcr.io/lydiaperspective/lyd-pi-zero-2w:latest`. Pull-request builds do
not publish packages.

## SD-card layout

The generated 8 GiB image uses an MBR partition table:

| Partition | Format | Purpose |
|---|---|---|
| 1 | FAT32, label `CIDATA` | VideoCore firmware and cloud-init NoCloud seed |
| 2 | ext4, label `boot` | OSTree boot entries and deployment kernel/initramfs |
| 3 | ext4, label `root` | bootc/OSTree system |

The Pi firmware does not provide UEFI. The image therefore uses the native Pi firmware and
an OSTree deployment synchronization hook rather than the x86 EFI/systemd-boot path. The
hook is run after staged OSTree deployments are finalized so the firmware points at the
selected deployment. The image uses the OSTree backend, not the composefs backend.

## First boot provisioning

Before powering on the Pi:

1. Flash `lyd-pi-zero-2w.img.xz` to a microSD card (8 GiB or larger).
2. Open the FAT32 `CIDATA` partition on your computer.
3. Edit `user-data` and replace `REPLACE_WITH_YOUR_PUBLIC_KEY` with your own SSH public key.
   The initial `alarm` account is created locked; password SSH and root login are disabled.
4. If using Wi-Fi, copy `wpa_supplicant.conf.example` to `wpa_supplicant.conf`, then edit
   the country, SSID, and password. The system applies it on first boot. If Wi-Fi is not
   configured, use a supported USB Ethernet adapter or serial console.
5. Safely eject the card, insert it into the Pi Zero 2 W, and power it on.

Find the DHCP address in your router and connect with `ssh alarm@<address>`. Tailscale is
enabled; join it with `sudo tailscale up`. Avahi provides mDNS discovery.

## Updating

On the Pi, run:

```sh
sudo bootc upgrade
sudo reboot
```

The image tracks `ghcr.io/lydiaperspective/lyd-pi-zero-2w:latest`. The Raspberry Pi firmware
boot hook synchronizes the staged OSTree deployment into its firmware-readable boot slot.
Use a clean reboot after an upgrade.

## Important limitations

- This is experimental until it has been boot-tested on physical Pi Zero 2 W hardware.
- CI validates image construction, the bootc container layout, and disk-image assembly; CI
  cannot prove the board's firmware, Wi-Fi, or SD host controller boots correctly.
- The target is Arch Linux ARM AArch64 and uses its `linux-rpi` kernel and Raspberry Pi
  firmware packages. The build explicitly checks for the Zero 2 W device tree.
- Firmware updates are not fully handled by bootc. Re-image when the Pi firmware package
  changes in a way that requires updating the FAT firmware files.
- The 512 MiB memory limit makes this a small server target. It intentionally excludes a
  desktop environment and container engine.
