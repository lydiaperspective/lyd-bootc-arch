#!/bin/bash
set -euo pipefail

# Install the static Cockpit module. It runs inside Cockpit and adds no web server or listening port.
install -d -m 0755 /usr/share/cockpit/lyd-server
install -m 0644 /ctx/flavor/cockpit-lyd-server/{manifest.json,index.html,index.js,style.css,README.md} /usr/share/cockpit/lyd-server/
install -Dm0755 /ctx/flavor/cockpit-lyd-server/compose-projects /usr/libexec/lyd/compose-projects
