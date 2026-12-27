# bootc-arch

An Arch Linux [bootc](https://github.com/bootc-dev/bootc) image: the whole OS is built as a
container image from a few small scripts, and a machine updates by pulling the next build
(`bootc upgrade`). Based on the [bootcrew](https://github.com/bootcrew/mono) Arch image: bootc
built from the latest stable release tag, a dracut initramfs, and the composefs backend with systemd-boot.

One base, several flavors. Each flavor adds its own desktop and apps:

- `kde`: minimal, hand-picked Plasma with Plasma Login Manager
- `htpc`: Plasma Bigscreen for a TV-first, remote-friendly interface, with Kodi, Jellyfin Desktop
  and VLC. Includes Plasma Keyboard for on-screen text entry using a controller.
- `cachyos`: CachyOS's KDE setup with its LTS kernel and the NVIDIA 580 driver, for an x86-64-v3 CPU
  and a GTX 1060. Needs UEFI boot.
  Includes FUSE 2, CUDA 12.9 runtime libraries and cuDNN 9.10.2 for Autochart on Linux.
  Select CUDA in Autochart and check the generation log for CPU fallback. Applications
  must support Pascal (compute capability 6.1). The development toolkit is omitted.
- `deck`: CachyOS Handheld for the Steam Deck: boots into Game Mode, with Plasma as Desktop Mode.
  Installing replaces SteamOS, and needs a USB keyboard
- `server`: headless, with Cockpit, firewalld, Podman Compose and a Cockpit Image Updates page
  for checking, applying and rolling back bootc image deployments

On the KDE and HTPC flavors, Discover also checks for and stages bootc image updates through
[PackageKit-bootc](https://github.com/FyraLabs/PackageKit-bootc). Discover is rebuilt from the
matching Arch release with a narrow compatibility exception for bootc (rpm-ostree systems remain
excluded). PackageKit is configured to use the bootc backend exclusively, so Discover manages the
OS image here rather than mutable Arch packages; the Flatpak backend remains available for apps.
Applying an image update stages it for the next boot, so a reboot is required.

The server image's Image Updates page is provided by
[cockpit-bootc](https://github.com/pbuchan-rh/cockpit-bootc). It is built into the image and uses
Cockpit's administrative access for image-management actions.

Every flavor has Tailscale (run `sudo tailscale up` once to join your tailnet) and QEMU with
libvirt. To enable SSH access over your tailnet, run `lyd setup tailscale ssh` after joining.
The desktop flavors also have virt-manager.

Each desktop flavor's Flatpaks are listed in its `flatpaks.txt` manifest and installed after the
first boot, once there is a network connection (`journalctl -u flatpak-setup` shows progress).

It's my personal image, so the package lists are what I use. It's built to be easy to change.
Still experimental.

## Make it yours

1. **`settings.env`**: the image name, the registry installs update from, language, keyboard,
   console font and timezone. The Justfile and the build scripts both read it.
2. **Packages**: `base/03cli.sh` for every flavor, `flavors/<name>/01desktop.sh` for the desktop,
   `flavors/<name>/02apps.sh` for graphical apps and which scripts from `apps/` to run.
3. **Flatpak groups**: add a `<group>.txt` file to `flatpak_groups/`, with one Flathub application
   ID per line. Blank lines and lines beginning with `#` are ignored. On an installed system,
   run `lyd install group <group>` to install that list for your user. For example,
   `lyd install group development`. New `.txt` files are picked up automatically on the next
   image build; no changes to the `lyd` command are needed.
4. **A new flavor**: copy `flavors/template/` to `flavors/<name>/` and fill it in.
5. **Config files**: `system_files/` mirrors the filesystem root and is copied into the image.
6. **My own apps** in `apps/` (Stresser, blacksail, Cryo Shade, drydock) are built from their
   GitHub repos. Keep or drop them in your flavor's `02apps.sh`. drydock, the update app, only
   works with the upstream author's registry and build server, so it's left out.

## Layout

| Folder | What it does |
|---|---|
| `base/` | Every flavor: pacman setup, kernel and firmware, audio, network, AMD and Intel graphics, CLI tools, then the language, keyboard, console font, timezone and registry from `settings.env` |
| `flavors/` | One folder per flavor: its desktop, login screen and apps |
| `flatpak_groups/` | User-installable Flatpak lists, available through `lyd install group` |
| `apps/` | Apps from outside the Arch repos: upstream releases (PCSX2, Mindustry), my own apps built from their git repos, and one AUR package (obs-vkcapture). Only run if a flavor's `02apps.sh` lists them |
| `finish/` | Always last: services, initramfs, cleanup and the `/var` layout bootc needs |
| `system_files/` | Files copied into the image as they are |

Scripts run by number within each folder, so a new numbered script needs no other change.
Everything is installed at build time: nothing on the running system updates itself.

## The `lyd` command

Every image has `lyd`, for custom tools (`system_files/usr/bin/lyd`). Run `lyd` to list them.

- `lyd setup server`: keeps your containers and services running after you log out
  (`loginctl enable-linger`)
- `lyd setup dns`: asks for a primary and a secondary DNS server (IPv4) and sets them for the whole
  system through NetworkManager, replacing the DNS servers from DHCP. Run it again to change them.
- `lyd setup sunshine` (CachyOS flavor): enables Sunshine's user service and opens its required
  TCP/UDP ports in UFW. Sunshine is installed in the image; open `https://localhost:47990` to
  complete its first-time setup. Setup starts Avahi and allows IPv4 mDNS multicast on
  default-route Ethernet and Wi-Fi interfaces (en*, eth*, wl*). Rerun setup after switching
  interfaces. If Moonlight discovery fails, use Add PC with the LAN address shown by setup.
  Run the command again after upgrading to add **Virtual Monitor** and **Steam (Virtual Monitor)**
  to the default Sunshine apps.json. Existing entries are preserved. Select KWin Screencast
  with automatic output in Sunshine and restart the service when idle. Use Plasma Wayland
  with one active physical screen. Run `sunshine-vmon test` for a ten-second test.
  The virtual display uses the client resolution and tries to match its refresh rate.
  Choose Quit App in Moonlight to restore the physical screen. Disconnecting alone can
  leave the session running. For manual recovery run `sunshine-vmon stop` as the desktop user.
- `lyd setup tailscale ssh`: enables Tailscale SSH after the machine has joined your tailnet. On
  the server flavor, it also assigns `tailscale0` to a dedicated Firewalld zone, allows SSH there,
  and removes SSH from the public zone. Your tailnet policy must permit SSH access.
- `lyd setup firewalld list`: on the server flavor, lists allowed ports and their descriptions.
- `lyd setup firewalld port <port[/tcp|udp]> <add|remove> <public|tailscale> <service name>`: adds
  or removes a named port rule. Omitting `/tcp` or `/udp` applies the change to both protocols.
  The `public` zone is reachable through the machine's normal network interfaces; `tailscale`
  applies only to the Tailscale interface. Changes are made permanent and Firewalld is reloaded.
  For example: `lyd setup firewalld port 8123/tcp add tailscale "Home Assistant"`.
- `lyd setup velora [--yes]`: downloads the Velora root certificate from `http://mausoleum.lan/root.crt`
  and adds it to the system trust store (`trust anchor --store`). It shows the certificate's
  fingerprint and asks for confirmation first, because the download is plain HTTP; `--yes` skips
  the question. Firefox and Flatpak apps keep their own certificate stores.
- `lyd drives add`: interactively configure an existing formatted partition as a managed drive under `/var/lydsrv/Mnt/`. It never formats or erases a drive.
- `lyd drives list|edit <name>|umount <name>|rm <name>`: inspect or manage configured drives. Removing a drive removes its mount configuration, not its data.
- `lyd pods <Media|Pictures|Backups|Storage|Config|Fileshare> mv <absolute-path>`: move a standardized Podman data folder to an active managed drive. The old directory is retained as a backup.
- `lyd install group <name>`: installs the Flathub app IDs in `flatpak_groups/<name>.txt`
  into your user's Flatpak installation. Run `lyd install group` to list available groups.

Drive and Podman storage commands are available on every flavor; all images include the shared `/var/lydsrv` layout and required tools. Podman itself is installed in the base image. On the server flavor, local virtual-console logins start in `/var/lydsrv`; SSH sessions and graphical terminals keep their normal starting directory.

## Build and test in a VM

Needs `just` and `podman`. The disk image steps use `sudo`.

```shell
just build            # the default flavor from settings.env, or: just build cachyos
just disk-image       # install it to bootable.img (or: just disk-image cachyos)
just run-vm           # boot it with systemd-vmspawn (UEFI), or: just qcow2 for GNOME Boxes
just ssh              # root shell in the running VM
```

Images are named `<IMAGE_NAME>-<flavor>`, for example `lyd-bootc-arch-kde`.

## Install

- **From a USB stick**: `just installer::iso` builds an installer ISO that boots into a small text
  installer: pick the flavor, the disk and whether to encrypt it, and it installs the image. Your
  user is created on the first boot. See [installer/README.md](installer/README.md).
- **Updates**: installed systems track `<REGISTRY>/<IMAGE_NAME>-<flavor>:latest`. Build, then
  `just rechunk` (splits the image into small layers, so updates download less) and `just push`.
- **On a disk**: `just install-image <file> <disk size in bytes> [flavor]` writes an image of the
  disk's exact size. Write it to the disk from a live USB with `dd`.
- **Roll back the OS (all flavors: cachyos, deck, htpc, kde, server)**: bootc keeps the previous deployment as its rollback deployment; it does not need a separate Btrfs snapshot. The systemd-boot menu is shown for 5 seconds at startup so you can select the previous deployment. Or run `sudo bootc rollback` and reboot to make it the next deployment.
- **Personal files**: bootc rollback leaves home directories unchanged. Back up personal files separately.
  On older installations, existing Snapper snapshots remain on disk. To permanently discard all home
  snapshots, first check that `sudo snapper list-configs` maps `home` to `/var/home` and review
  `sudo snapper -c home list`. Before upgrading, run
  `sudo systemctl mask --now home-snapshots.service snapper-timeline.timer snapper-cleanup.timer`
  and then `sudo snapper -c home delete-config`. The timers are shared by all Snapper configurations.
- **Secure Boot must be off**: systemd-boot in the image is unsigned.
- **First boot**: the console asks for a username and password, then the login screen starts.
  That user can use `sudo` (wheel); root stays locked. On HTPC, the account is automatically
  signed in to Plasma Bigscreen on startup. On the server flavor, local console sessions start in
  `/var/lydsrv`.

`.github/workflows/build.yml` builds every flavor daily (the list is in its `matrix`), pushes them
to ghcr.io and verifies the Cosign signature before advancing `latest`. `cosign.pub` is the
public key:

```shell
cosign verify --key cosign.pub ghcr.io/lydiaperspective/lyd-bootc-arch-kde:latest
```

To set up signing, run `cosign generate-key-pair` (no password), commit your `cosign.pub` and put the
private key in the `SIGNING_SECRET` repository secret.

Local publishing with `just push` requires Cosign 2.6.3, skopeo, registry login and a matching
ignored `cosign.key`. Signing logs the image digest in Rekor. Keep the private key off the ISO.
New installs check the signature before partitioning and track the signed repository.
On upgrades, review any local `/etc/containers/policy.json` override before relying on the
image policy under `/usr/share/containers`. The first upgrade uses the previous OS policy.

Image service links now live in `/usr/lib/systemd`. Check existing overrides with
`systemd-delta`. Use `systemctl mask --now UNIT` for services you want to keep off.
An earlier local disable may need a mask before upgrading.

Run `bootfetch` or `fastfetch` to identify the deployment. Distrobox is in the common base.
The bootc compilation cache lives on the build host. Fresh CI runners start cold.

## Credits

Built on [bootcrew/mono](https://github.com/bootcrew/mono), [bootc](https://github.com/bootc-dev/bootc),
[Cockpit](https://cockpit-project.org/) and [cockpit-bootc](https://github.com/pbuchan-rh/cockpit-bootc).
Licensed under the Apache License 2.0.
