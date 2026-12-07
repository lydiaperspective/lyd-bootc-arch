#!/bin/bash
set -ouex pipefail

# Snapshots of /var/home (btrfs): at every boot (system_files/usr/libexec/home-snapshots) and
# hourly, with old ones cleaned up
pacman -S --noconfirm snapper
systemctl enable home-snapshots.service snapper-timeline.timer snapper-cleanup.timer
