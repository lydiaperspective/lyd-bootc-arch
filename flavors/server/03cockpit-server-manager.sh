#!/bin/bash
set -ouex pipefail
# Install the native Cockpit inventory module only on the server flavor.
install -d -m 0755 /usr/share/cockpit/lyd-server
install -m 0644 /ctx/flavor/cockpit-lyd-server/{manifest.json,index.html,index.js,style.css} /usr/share/cockpit/lyd-server/
