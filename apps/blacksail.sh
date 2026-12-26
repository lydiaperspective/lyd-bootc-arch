#!/bin/bash
set -ouex pipefail

# blacksail (my own Wine prefix manager on umu-launcher and GE-Proton, replaces Bottles) built
# with the PKGBUILD in its GitHub repo, which builds the latest commit, so every image build
# packages it fresh and pacman owns the files. Its runtime dependencies are in the flavor's 02apps.sh;
# base-devel and git are already in the image. makepkg installs the Python build tools and
# removes them again.
bash /ctx/apps/makepkg.sh https://github.com/sleepyoh/blacksail.git packaging/arch --nocheck
