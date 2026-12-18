#!/bin/bash
set -euo pipefail

# Install the static Cockpit module. It runs inside Cockpit and adds no web server or listening port.
install -d -m 0755 /usr/share/cockpit/lyd-server
cp -a /ctx/flavor/cockpit-lyd-server/. /usr/share/cockpit/lyd-server/
find /usr/share/cockpit/lyd-server -type d -exec chmod 0755 {} +
find /usr/share/cockpit/lyd-server -type f -exec chmod 0644 {} +
