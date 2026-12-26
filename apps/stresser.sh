#!/bin/bash
set -ouex pipefail

# Stresser (my own CPU/GPU stress test and monitor) built with the PKGBUILD in its GitHub repo,
# which packages the latest commit against the image's current Qt, same as blacksail. It needs
# qt6-base, which comes with pyside6 from the flavor's 02apps.sh.
bash /ctx/apps/makepkg.sh https://github.com/sleepyoh/stresser.git packaging/arch
