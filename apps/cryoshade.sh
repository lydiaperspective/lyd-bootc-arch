#!/bin/bash
set -ouex pipefail

# Cryo Shade (my own settings program for the Cryo Shade mouse) built with the PKGBUILD in its
# GitHub repo, which packages the latest commit, same as blacksail. The package includes the udev
# rule that lets the logged-in user configure the mouse. It needs pyside6, from the flavor's 02apps.sh.
bash /ctx/apps/makepkg.sh https://github.com/sleepyoh/cryo-shade.git packaging/arch
