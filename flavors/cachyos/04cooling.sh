#!/bin/bash
set -euo pipefail

# The Qt client talks to coolercontrold. The 580xx driver already
# supplies NVML. liquidctl adds support for compatible USB pumps and hubs.
pacman -S --needed --noconfirm coolercontrol coolercontrold lm_sensors liquidctl

# Load Intel CPU and MSI B250M PRO-VD (NCT6795D) sensors before CoolerControl starts.
install -Dm644 /dev/stdin /usr/lib/modules-load.d/cachyos-sensors.conf <<'MODULES'
coretemp
nct6775
MODULES

# Keep the separate fancontrol daemon off so only one program writes fan speeds.
systemctl enable coolercontrold.service
