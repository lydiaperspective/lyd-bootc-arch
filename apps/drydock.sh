#!/bin/bash
set -ouex pipefail

# drydock (my own update app for this image) built with the PKGBUILD in its GitHub repo, which
# packages the latest commit, same as blacksail. It needs pyside6, from the flavor's 02apps.sh.
bash /ctx/apps/makepkg.sh https://github.com/sleepyoh/drydock.git packaging/arch --nocheck
