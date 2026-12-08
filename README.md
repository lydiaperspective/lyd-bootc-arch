# bootc-arch

An Arch Linux [bootc](https://github.com/bootc-dev/bootc) image: the whole OS is built as a
container image from a few small scripts, and a machine updates by pulling the next build
(`bootc upgrade`). Based on the [bootcrew](https://github.com/bootcrew/mono) Arch image: bootc
built from git, a dracut initramfs, and the composefs backend with systemd-boot.

One base, several flavors. Each flavor adds its own desktop and apps:

- `kde`: minimal, hand-picked Plasma with Plasma Login Manager
- `gnome`: minimal, hand-picked GNOME with GDM, plus Dash to Dock and Blur My Shell
- `cachyos`: CachyOS's KDE setup with its LTS kernel and the NVIDIA 580 driver, for an AMD FX-6300
  and a GTX 1060. Needs UEFI boot
- `deck`: CachyOS Handheld for the Steam Deck: boots into Game Mode, with Plasma as Desktop Mode.
  Installing replaces SteamOS, and needs a USB keyboard
- `server`: headless, with Cockpit, firewalld, Podman Compose and a Cockpit Image Updates page
  for checking, applying and rolling back bootc image deployments

The server image's Image Updates page is provided by
[cockpit-bootc](https://github.com/pbuchan-rh/cockpit-bootc). It is built into the image and uses
Cockpit's administrative access for image-management actions.

Every flavor has Tailscale (run `sudo tailscale up` once to join your tailnet) and QEMU with
libvirt. The desktop flavors also have virt-manager.

A flavor's Flatpaks are listed in its apps script and installed after the first boot, once there is
a network connection (`journalctl -u flatpak-setup` shows progress).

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

### Full server migration

The server flavor includes a USB migration workflow for rootless Podman Compose deployments.
Connect and mount an external drive, then run:

```shell
sudo lyd server backup /path/to/mounted-usb
sudo lyd server list /path/to/mounted-usb
sudo lyd server verify /path/to/mounted-usb
sudo lyd server inspect /path/to/mounted-usb/lyd-server-backups/<backup>.tar.gz
```

On a fresh Lyd Server installation, connect the same drive and run:

```shell
sudo lyd server restore /path/to/mounted-usb
```

The backup stops rootless containers cleanly, copies Compose projects from
`/var/lydsrv/Pods`, copies the standardized `Media`, `Pictures`, `Backups`,
`Storage`, `Config` and `Fileshare` folders (including data stored behind
Lyd-managed folder symlinks), archives every rootless Podman named volume,
backs up any additional bind-mount sources referenced by containers, and saves
rootless user container configuration, custom network definitions and enabled
user services. It then verifies the archive and restarts the
containers that were running before the backup. The backup is a copy; it does
not remove source data.

Restore checks the archive checksum and payload hashes, refuses to overwrite
non-empty destination folders or existing containers/volumes, restores the
data and named volumes, recreates custom Podman networks and starts discovered
Compose projects. It also checks that the rootless Podman UID/GID mappings
match the source, because those mappings affect ownership inside containers.
The USB backup is never deleted by restore.

**Important:** this workflow migrates rootless Podman Compose projects. It
records metadata for standalone containers but does not automatically recreate
them. Data written only into a container's writable layer (rather than a named volume
or bind mount), container logs, Podman-managed secret objects and local image
layers are not exported;
recreate secret objects from their original secure source and make locally-only
images available to the new host before restoring. External disks are backed up
by copying the data in the standardized folders; their mount configuration must
be set up again on the new installation. Additional bind-mount data is restored
to its original host path when that path is absent or empty; conflicts are saved
under `/var/lydsrv/Backups/lyd-migration-conflicts/` for manual review rather
than overwriting the new installation. Keep the old server and backup until
every restored service has been checked. Store the USB backup securely because
Compose environment files and container configuration can contain credentials.

- `lyd setup server`: keeps your containers and services running after you log out
  (`loginctl enable-linger`)
- `lyd install group <name>`: installs the Flathub app IDs in `flatpak_groups/<name>.txt`
  into your user's Flatpak installation. Run `lyd install group` to list available groups.

## Build and test in a VM

Needs `just` and `podman`. The disk image steps use `sudo`.

```shell
just build            # the default flavor from settings.env, or: just build gnome
just disk-image       # install it to bootable.img (or: just disk-image gnome)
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
- **Roll back the OS (all flavors: cachyos, deck, kde, server)**: bootc keeps the previous deployment as its rollback deployment; it does not need a separate Btrfs snapshot. The systemd-boot menu is shown for 5 seconds at startup so you can select the previous deployment. Or run `sudo bootc rollback` and reboot to make it the next deployment.
- **Roll back files**: the disk is btrfs, and `/var/home` is snapshotted at every boot and hourly.
  `sudo snapper -c home list` shows the snapshots, and their files are in
  `/var/home/.snapshots/<number>/snapshot/`: copy back what you need.
- **Secure Boot must be off**: systemd-boot in the image is unsigned.
- **First boot**: the console asks for a username and password, then the login screen starts.
  That user can use `sudo` (wheel); root stays locked.

`.github/workflows/build.yml` builds every flavor daily (the list is in its `matrix`), pushes them
to ghcr.io and, once a signing key is set up (below), signs them with cosign. `cosign.pub` is the
public key:

```shell
cosign verify --key cosign.pub ghcr.io/lydiaperspective/lyd-bootc-arch-kde:latest
```

To set up signing, run `cosign generate-key-pair` (no password), commit your `cosign.pub` and put the
private key in the `SIGNING_SECRET` repository secret.

## Credits

Built on [bootcrew/mono](https://github.com/bootcrew/mono), [bootc](https://github.com/bootc-dev/bootc),
[Cockpit](https://cockpit-project.org/) and [cockpit-bootc](https://github.com/pbuchan-rh/cockpit-bootc).
Licensed under the Apache License 2.0.
