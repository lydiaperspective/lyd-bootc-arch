# Lyd Server Manager

A Cockpit module installed at `/usr/share/cockpit/lyd-server`. It has its own
web entry point at `https://127.0.0.1:9443/lyd-server` on the server. It uses
the same Cockpit HTTPS service, login, and administrative access controls.
The existing **Server Manager** entry on port 9090 is still available.

## Connect remotely

Port 9443 binds only to the server's IPv4 loopback address and is not opened
in Firewalld. From your workstation, forward it over SSH:

```sh
ssh -N -L 127.0.0.1:9443:127.0.0.1:9443 user@server
```

With that terminal open, visit `https://127.0.0.1:9443/lyd-server` in your
browser and sign in with your usual Cockpit account. **Host Tools** opens the
installed disks, accounts, services, logs, hardware, networking, Podman,
bootc updates, terminal, file browser and virtual machine pages in that same
web session.

## Current features

- Overview of live TCP/UDP listeners, Firewalld port rules, NetworkManager devices, rootless Podman containers and `lyd tailscale serve list` output.
- Sortable port/rule/container tables; port filters for search, protocol, interface, Firewalld zone, container, direct firewall exposure and configured Tailscale Serve backends.
- Firewalld zone/rule discovery, runtime vs permanent port-rule state, legacy/new `firewalld-ports.tsv` metadata parsing, and add/remove for lyd-managed single-port rules in `public` and `tailscale`.
- Network interface/address discovery.
- Rootless Podman inventory in the Cockpit user's context, with read-only Compose-project grouping from Podman labels and Quadlet associations from systemd-unit labels.
- Tailscale peer/connection overview from `tailscale status --json`, plus lyd-managed Serve endpoints.
- User systemd services in application discovery.
- Separate navigation for Applications, Tailscale, Compose, Quadlets, Activity and Settings. Workflows that are not implemented yet are explicitly marked, and unmanaged configuration is not changed.

## Creating a Compose project

Open **Compose Projects → New Compose project**. Use the guided fields for a single
service, or use manual mode to edit a multi-service Compose YAML file. The project
is saved in a private directory at `/var/lydsrv/Pods/<name>/`, with `compose.yml`
and an optional `.env`. **Start project** runs the definition with the signed-in
user's rootless Podman context. Existing project directories cannot be overwritten.

Review the literal published host ports to open prefilled Firewalld and Tailscale
Serve forms after saving. Each change requires separate confirmation. Compose
variable interpolation and ranged mappings are not included in the port preview.
When configuring Serve, use a loopback HTTP backend such as `127.0.0.1:8080`.

**Lyd Storage** shows the current paths and resolved locations of the standardized
folders, including symlink targets. Move supported folders with `lyd pods` from
the Cockpit Terminal.

## Safety and compatibility

The existing `lyd firewall` and `lyd tailscale serve` commands remain the configuration interface and metadata source. The UI recognizes the legacy 3-field firewall TSV (`zone`, `port/protocol`, `description`) and the newer 4-field TSV (`zone`, `port`, `protocol`, `description`). GUI-triggered privileged `lyd` calls set `LYD_SERVER_MANAGER=1`; the network-management CLI only accepts that opt-in when running as root. Ordinary root invocations remain rejected, preserving the existing CLI guard.

The UI never automatically opens a port, enables Funnel, alters tailnet policy, or manages root-owned Podman containers. Rules and Tailscale endpoints without recognized lyd metadata are displayed as externally managed and cannot be removed from this view. Listener and firewall observations are informational; they do not prove external reachability.

## Build/install

`flavors/server/03cockpit-server-manager.sh` copies the static module into the image. Cockpit discovers it from its package manifest. The package is built only into the server flavor and needs no Node/npm build step.

## Acceptance checks

- Build and boot the server image, then open Server Manager in Cockpit.
- Verify 9443 only listens on `127.0.0.1` and the existing 9090 listener still works.
- Connect through an SSH forward, sign in at `/lyd-server`, and open the installed Host Tools.
- Compare sockets, interfaces, runtime/permanent firewall zones, Tailscale Serve entries and containers with host commands.
- Verify refresh is read-only, and test with administrative access unavailable and Tailscale disconnected.
- Confirm rootless container inventory remains in the signed-in user's Podman context.
