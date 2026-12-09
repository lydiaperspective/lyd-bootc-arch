#!/bin/bash
set -ouex pipefail

# Install this flavor's Flatpaks after first boot, when /var and the network are available.
install -Dm644 /ctx/flavor/flatpaks.txt /usr/share/lyd/flatpaks
