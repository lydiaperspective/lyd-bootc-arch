# Lyd Pi Zero 2 W

A small, headless Arch Linux ARM system for the Raspberry Pi Zero 2 W. This is a separate ARM64 root-filesystem and SD-card image build; it does not use the x86 bootc Containerfile or installer.

## Included

- Arch Linux ARM AArch64 userspace from the official Raspberry Pi AArch64 root filesystem
- OpenSSH for remote administration
- systemd-networkd and a first-boot Wi-Fi setup hook
- Tailscale, Avahi/mDNS, and small command-line diagnostics (htop, tmux, jq, rsync)
- No desktop environment and no container engine, to keep the footprint modest on the Zero 2 W's 512 MiB RAM

## Build

The image is built on a native ARM64 GitHub Actions runner. Run the dedicated **Build Pi Zero 2 W** workflow manually, or use the artifact produced by a pull-request build.

The output is an 8 GiB raw SD-card image compressed as `lyd-pi-zero-2w.img.xz`, plus a SHA-256 checksum. Use a microSD card at least 8 GiB.

## First boot

1. Write `lyd-pi-zero-2w.img.xz` to a microSD card with Raspberry Pi Imager (use its custom image option) or another image-writing utility.
2. Before inserting the card into the Pi, open the FAT32 partition named `LYDBOOT`.
3. Copy `/lyd/wpa_supplicant.conf.example` to `/lyd/wpa_supplicant.conf`.
4. Edit the copied file: set your Wi-Fi country code, network name (SSID), and Wi-Fi password. Keep the quotes around the SSID and password.
5. Safely eject the card, insert it into the Pi Zero 2 W, and power it on. Give the first boot a few minutes.
6. The Arch Linux ARM base image provides the initial `alarm` account. Its initial password is `alarm`; change it immediately after your first login. SSH is enabled. Find the Pi's DHCP address in your router, then connect with `ssh alarm@<address>`.
7. To join Tailscale, run `sudo tailscale up` after connecting.

If Wi-Fi is not configured before the first boot, the system remains accessible through a supported USB Ethernet adapter or local serial console; the Wi-Fi setup service will skip configuration until the file is present. After adding the file, reboot to apply it.

## Notes

- This target is experimental until the image has been boot-tested on physical Pi Zero 2 W hardware.
- The official Arch Linux ARM AArch64 Raspberry Pi root filesystem is used as the base. Its platform instructions identify the Zero 2 W as ARMv8/AArch64 and describe this image path as using the mainline kernel and U-Boot.
- The Pi Zero 2 W has 512 MiB RAM. Keep workloads small; this image intentionally excludes desktop packages and Podman.
- Do not expose SSH directly to the public internet. Prefer Tailscale or a trusted LAN.
