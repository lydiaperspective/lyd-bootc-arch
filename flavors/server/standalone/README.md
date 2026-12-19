# Standalone Lyd Server Manager

This is a separate HTTPS application. It does not use Cockpit packages,
its web service, its JavaScript bridge, or its credentials database.
Sign in with a local non-root `wheel` account using Linux PAM. The
storage setup is restricted to the recorded Lyd storage administrator.

## Try it on the server flavor

The service is installed but disabled by default. On the server:

```sh
sudo systemctl enable --now lyd-server-manager.service
```

From another computer, forward the loopback listener over SSH:

```sh
ssh -N -L 127.0.0.1:9444:127.0.0.1:9444 user@server
```

Open `https://127.0.0.1:9444/`. The service creates its own self-signed TLS
certificate in `/var/lib/lyd-server-manager/` on first start. It does not
open any Firewalld ports and does not change the existing Cockpit service.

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

This first standalone version covers sign-in and storage. Compose,
exposure, hardware, updates, terminal and the other existing Cockpit
workflows have not been migrated to the standalone application yet.
