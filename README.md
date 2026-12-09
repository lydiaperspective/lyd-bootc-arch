# bootc-arch

An Arch Linux [bootc](https://github.com/bootc-dev/bootc) image: the whole OS is built as a
container image from a few small scripts, and a machine updates by pulling the next build
(`bootc upgrade`). Based on the [bootcrew](https://github.com/bootcrew/mono) Arch image: bootc
built from git, a dracut initramfs, and the composefs backend with systemd-boot.

One base, several flavors. Each flavor adds its own desktop and apps:

- `kde`: minimal, hand-picked Plasma with Plasma Login Manager
- `htpc`: Plasma Bigscreen for a TV-first, remote-friendly interface, with Kodi, Jellyfin Desktop
  and VLC. Includes Plasma Keyboard for on-screen text entry using a controller.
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
- `lyd setup tailscale ssh`: enables Tailscale SSH after the machine has joined your tailnet. On
  the server flavor, it also assigns `tailscale0` to a dedicated Firewalld zone, allows SSH there,
  and removes SSH from the public zone. Your tailnet policy must permit SSH access.
- `lyd setup firewalld list`: on the server flavor, lists allowed ports and their descriptions.
- `lyd setup firewalld port <port[/tcp|udp]> <add|remove> <public|tailscale> <service name>`: adds
  or removes a named port rule. Omitting `/tcp` or `/udp` applies the change to both protocols.
  The `public` zone is reachable through the machine's normal network interfaces; `tailscale`
  is reachable only over the tailnet.
- `lyd drives add`: configure an already-formatted partition as a Lyd-managed drive.
- `lyd drives list`: list configured drives and their mount status.
- `lyd drives edit <name>`: change a drive's mount point or options.
- `lyd drives umount <name>`: unmount a managed drive.
- `lyd drives rm <name>`: remove a drive's mount configuration (does not erase its data).
- `lyd pods <Media|Pictures|Backups|Storage|Config|Fileshare> mv <absolute-path>`: move a standard
  Podman data folder to a managed drive. Existing data is retained as a backup.
- `lyd install group <name>`: install a named Flatpak group for the current user.

See `lyd` for the exact syntax and available commands.
