# Standalone Lyd Server Manager

This is a separate HTTPS application. It does not use Cockpit packages,
its web service, its JavaScript bridge, or its credentials database.
Sign in with a local non-root `wheel` account using Linux PAM. The
storage setup is restricted to the recorded Lyd storage administrator.

## Try it on the server flavor

The Server image starts the service by default. From another computer
on the LAN, open `https://<server-lan-ip>:9444/`. Run `ip -4 -brief address`
on the server if you need to find its address. The default `public`
Firewalld zone allows TCP 9444 from `10.0.0.0/8`, `172.16.0.0/12`, and
`192.168.0.0/16`; the application also checks the connection's source
address.

The service creates a self-signed TLS certificate in
`/var/lib/lyd-server-manager/` on first start. It includes the IPv4
addresses present at that time. Verify the certificate before accepting it
in your browser, or install a trusted certificate at the configured path.
If the LAN address changes, use a certificate valid for the new address.

An SSH tunnel is still an option:

```sh
ssh -N -L 127.0.0.1:9444:127.0.0.1:9444 user@server
```

Then open `https://127.0.0.1:9444/`. The standalone service does not change
Cockpit's listeners.

## Storage setup

Skip the setup if the standard folders are already where you want them.
Choose an already formatted partition and name its mount folder. The
wizard mounts it now and can also mount it at boot. The only allowed
mount destinations are direct children of `/var/lydsrv/Mnt/`. Mounted
or previously configured volumes are not replaced or reformatted.
For ext4, Btrfs, or XFS, opt in to changing the filesystem root directory's
ownership and permissions if the storage administrator needs write access.
The change is limited to that directory.

Then choose an empty standard folder and an active Lyd filesystem.
The wizard creates a same-named directory on that disk and preserves the
standard path as a symlink. The account needs permission to create a
directory on the mounted filesystem. Folder placement refuses existing
data; retain the existing `lyd pods` workflow for its supported migrations.
`Mnt` itself is the fixed mount root, not a movable folder.

## Dashboard and Compose

Sign-in lands on **Overview**, with host uptime, memory and load. The main
navigation links to **Compose**, **CasaOS Catalog**, **Containers**, **Ports**,
and **Storage**. Storage setup can be skipped and reopened whenever needed.

**Storage customization** lets you link an empty standard folder beneath a
mounted disk, choose a relative subfolder, retarget an existing standard link
without moving its old data, or create an additional custom path under
`/var/lydsrv/`. Filesystems themselves always mount directly under
`/var/lydsrv/Mnt/<name>/`. `Mnt` and `Pods` are reserved paths. Use
`lyd pods` to move existing data safely.

**CasaOS Catalog** browses the IceWhaleTech CasaOS/ZimaOS App Store. A
selected template is fetched at the catalog's pinned Git revision and its
`/DATA` bind mounts are translated to `/var/lydsrv` paths. Review and edit
the third-party YAML, ports, privileges, mounts, and `.env` values before
saving a project. Saving records its source revision but does not start the
container, publish firewall rules, or change existing deployments.

Use **Compose → New Compose project** for the guided editor or switch to
manual YAML for multiple services. Preview literal published ports or
save under `/var/lydsrv/Pods/<name>/`, with an optional `.env`. Start and
stop saved projects from their detail pages. **Containers** lists the
signed-in user's rootless Podman containers. If the user systemd manager
is unavailable, run `lyd setup server` as that user to enable lingering.

Firewalld and Tailscale editing, hardware, updates, terminal, and the
remaining Cockpit workflows have not been migrated yet.
