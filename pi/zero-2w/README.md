# Lyd Pi Zero 2 W — Arch Linux ARM bootc

Experimental headless Arch Linux ARM OctoPrint image for the Raspberry Pi Zero 2 W (512 MiB RAM).
It is an OCI bootable container managed by bootc/OSTree, with OctoPrint, Tailscale, SSH,
and USB webcam streaming. Updates are delivered through the image reference configured at install time.

## Build and CI

The **Build Pi Zero 2 W** workflow runs on a native ARM64 GitHub runner. It:

1. downloads the official Arch Linux ARM Raspberry Pi AArch64 root filesystem;
2. verifies the upstream OpenPGP signature against the vendored Arch Linux ARM build key;
3. builds the bootc OCI image and checks it with bootc container lint;
4. installs it to an SD-card layout and synchronizes OSTree deployments to the Raspberry Pi's
   native VideoCore firmware boot partition;
5. uploads a compressed raw SD-card image and SHA-256 checksum.

The image installs OctoPrint 2.0.3 in a dedicated Python virtual environment, µStreamer for
USB UVC webcams, and Nginx as a same-origin reverse proxy. µStreamer is built from a pinned
upstream commit. OctoPrint runs as an unprivileged octoprint user; µStreamer runs as a separate webcam user.

The workflow has a workflow_dispatch trigger for manual builds. A successful main-branch
run also publishes ghcr.io/lydiaperspective/lyd-pi-zero-2w:latest. Pull-request builds do
not publish packages.

## SD-card layout

| Partition | Format | Purpose |
|---|---|---|
| 1 | FAT32, label CIDATA | VideoCore firmware and cloud-init NoCloud seed |
| 2 | ext4, label boot | OSTree boot entries and deployment kernel/initramfs |
| 3 | ext4, label root | bootc/OSTree system |

The Pi firmware does not provide UEFI. The image therefore uses the native Pi firmware and
an OSTree deployment synchronization hook rather than the x86 EFI/systemd-boot path. The
hook is run after staged OSTree deployments are finalized so the firmware points at the
selected deployment. The image uses the OSTree backend, not the composefs backend.

## First boot provisioning

Before powering on the Pi:

1. Flash lyd-pi-zero-2w.img.xz to a microSD card (8 GiB or larger).
2. Open the FAT32 CIDATA partition on your computer.
3. Edit user-data and replace REPLACE_WITH_YOUR_PUBLIC_KEY with your own SSH public key.
   The initial alarm account is created locked; password SSH and root login are disabled.
4. If using Wi-Fi, copy wpa_supplicant.conf.example to wpa_supplicant.conf on the
   CIDATA partition, then edit the country, SSID, and password.
5. Safely eject the card, insert it into the Pi Zero 2 W, and power it on.

### Changing Wi-Fi later

You can change the saved Wi-Fi network without reflashing the card or logging into the Pi:

1. Shut the Pi down cleanly and remove power.
2. Remove the microSD card and open its FAT32 partition labelled `CIDATA` on your computer.
3. Edit `wpa_supplicant.conf` in the root of that partition. Change the `ssid`, `psk`,
   and, if needed, `country`. You can add multiple `network={...}` blocks if the Pi should
   be able to join more than one known network.
4. Save the file, safely eject the card, put it back in the Pi, and power it on.

The startup service copies the file into the system and restarts `wpa_supplicant@wlan0`
on every boot, so edits to the CIDATA file are applied on the next boot. The Pi must be
powered off while you edit the card; changes are not hot-reloaded while it is running.
The FAT32 partition does not provide Unix file permissions. Treat the SD card and this
file as sensitive because the Wi-Fi password is stored in readable form.

Find the DHCP address in your router and connect with ssh alarm@<address>. Tailscale is
enabled; join it with sudo tailscale up. Avahi provides mDNS discovery.

After joining the tailnet, open OctoPrint at http://<tailscale-ip>/ (or
http://lyd-pi-zero-2w.local/ from a LAN client with mDNS support). Nginx proxies the web
interface to OctoPrint on localhost port 5000 and webcam endpoints under /webcam/.
OctoPrint is not exposed directly on port 5000.

## OctoPrint, printer and USB webcam

- OctoPrint starts automatically as the unprivileged octoprint service user.
- Printer USB serial access is provided through the Arch uucp group. The service receives
  that supplementary group, so /dev/ttyUSB* and /dev/ttyACM* devices can be used without
  running OctoPrint as root.
- The USB webcam is expected to appear as /dev/video0. The streamer runs as a separate
  webcam service user with the video supplementary group.
- µStreamer starts automatically at 640x480 and 5 FPS, using one encoder worker to reduce
  load on the Zero 2 W. It listens only on localhost port 8080; Nginx exposes the stream as
  /webcam/stream and snapshots as /webcam/snapshot.
- The Classic Webcam plugin is preconfigured to use those same-origin stream and snapshot
  URLs. FFmpeg is installed for OctoPrint timelapse rendering; timelapse capture mode
  defaults to off so it can be enabled when wanted.

Useful camera diagnostics:

    v4l2-ctl --list-devices
    v4l2-ctl --device=/dev/video0 --list-formats-ext
    systemctl status octoprint ustreamer nginx
    journalctl -u ustreamer -b

If your webcam appears under a different video device, adjust the --device argument in
ustreamer.service with a systemd override. Some USB cameras expose multiple video nodes;
use the node that supports image capture.

## Updating

On the Pi, run:

    sudo bootc upgrade
    sudo reboot

The image tracks ghcr.io/lydiaperspective/lyd-pi-zero-2w:latest. The Raspberry Pi firmware
boot hook synchronizes the staged OSTree deployment into its firmware-readable boot slot.
Use a clean reboot after an upgrade.

## Important limitations

- This is experimental until it has been boot-tested on physical Pi Zero 2 W hardware.
- CI validates image construction, the bootc container layout, and disk-image assembly; CI
  cannot prove the board's firmware, Wi-Fi, or SD host controller boots correctly.
- The target is Arch Linux ARM AArch64 and uses its linux-rpi kernel and Raspberry Pi
  firmware packages. The build explicitly checks for the Zero 2 W device tree.
- Firmware updates are not fully handled by bootc. Re-image when the Pi firmware package
  changes in a way that requires updating the FAT firmware files.
- The 512 MiB memory limit makes this a small server target. It intentionally excludes a
  desktop environment and container engine. The webcam defaults are deliberately modest;
  camera encoding, Wi-Fi traffic and OctoPrint all compete for limited CPU and memory.
- OctoPrint's recommended hardware includes the Zero 2 W, but adding a webcam or plugins can
  still cause slow page loads or print-performance issues. Test the printer and camera
  together before relying on it for long unattended prints.
