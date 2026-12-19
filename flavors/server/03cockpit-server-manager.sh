#!/bin/bash
set -euo pipefail

# Install the module and its private HTTPS entry point on Cockpit's existing web service.
install -d -m 0755 /usr/share/cockpit/lyd-server
install -m 0644 /ctx/flavor/cockpit-lyd-server/{manifest.json,index.html,index.js,style.css,README.md} /usr/share/cockpit/lyd-server/
install -Dm0755 /ctx/flavor/cockpit-lyd-server/compose-projects /usr/libexec/lyd/compose-projects
install -Dm0644 /ctx/flavor/cockpit-lyd-server/lyd-server-listener.conf \
    /usr/lib/systemd/system/cockpit.socket.d/50-lyd-server-listener.conf
