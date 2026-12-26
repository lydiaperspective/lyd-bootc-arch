#!/bin/bash
set -euo pipefail

# The Qt client talks to coolercontrold. The 580xx driver already
# supplies NVML. liquidctl adds support for compatible USB pumps and hubs.
pacman -S --needed --noconfirm coolercontrol coolercontrold lm_sensors liquidctl

# Load the Intel CPU sensor before the daemon enumerates hwmon devices.
# Board-specific Super I/O drivers belong in /etc/modules-load.d after detection.
install -Dm644 /dev/stdin /usr/lib/modules-load.d/cachyos-sensors.conf <<'MODULES'
coretemp
MODULES

# Keep the separate fancontrol daemon off so only one program writes fan speeds.
systemctl enable coolercontrold.service
