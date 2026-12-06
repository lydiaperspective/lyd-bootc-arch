#!/bin/bash
set -ouex pipefail

# Stresser (my own CPU/GPU stress test and monitor) built from its GitHub repo, so every image
# build compiles the latest commit against the image's current Qt. Build tools and qt6-base are
# already in the image (base-devel, git, pyside6), so there's nothing to install or remove.
git clone --depth 1 https://github.com/sleepyoh/stresser.git /tmp/stresser
cd /tmp/stresser
qmake6 PREFIX=/usr
make -j"$(nproc)"
# Installs /usr/bin/stresser, its .desktop file and its icon
make install
cd /
rm -rf /tmp/stresser

# Let wheel read RAPL energy counters (package and core) so Stresser can show package power
# without root. Root-only by default because of PLATYPUS (CVE-2020-8694); accepted on a
# single-user PC.
install -Dm644 /dev/stdin /usr/lib/udev/rules.d/70-rapl.rules <<'EOF'
ACTION=="add", SUBSYSTEM=="powercap", KERNEL=="intel-rapl:*", RUN+="/usr/bin/chgrp wheel /sys%p/energy_uj", RUN+="/usr/bin/chmod g+r /sys%p/energy_uj"
EOF
