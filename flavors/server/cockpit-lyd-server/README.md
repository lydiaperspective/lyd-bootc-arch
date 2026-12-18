# Lyd Server Manager

Native Cockpit module installed only on the server flavor. The initial inventory is read-only and uses Cockpit authentication; rootless Podman runs as the signed-in user.

## Acceptance checks

- Build and boot the server image, then open Server Manager in Cockpit.
- Compare listening sockets, interfaces, runtime and permanent firewall zones, Tailscale services and containers with the corresponding host commands.
- Repeat without administrative access and with Tailscale disconnected.
- Verify that refreshing does not modify host configuration.

Firewall configuration alone does not establish actual network reachability. Configuration editing and unified application management remain future work.
