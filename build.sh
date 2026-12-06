#!/bin/bash
set -ouex pipefail

# Runs inside the image build. /ctx is the repo, with the chosen flavor's folder as /ctx/flavor
# (see the Containerfile).

: "${FLAVOR:?No flavor given: build with just build <flavor>, or podman build --build-arg FLAVOR=<flavor>}"

# Load settings.env, exported so every script below can use the settings
set -a
# shellcheck source=settings.env
source /ctx/settings.env
set +a

# Copy system_files/ from the repo into the image root
cp -avf /ctx/system_files/. /

# Run the scripts in this order, by number within each folder. The flavor's
# 02apps.sh picks which apps it wants from apps/.
for script in \
    /ctx/base/*.sh \
    /ctx/flavor/*.sh \
    /ctx/finish/*.sh
do
    echo "=== Running ${script#/ctx/}"
    bash "$script"
done

echo "Build process completed."
