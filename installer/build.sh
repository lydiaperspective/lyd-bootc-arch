#!/bin/bash
set -euo pipefail

# Builds the installer ISO. Runs inside a privileged Arch Linux container (just installer::iso):
# /src is this repo (read-only), /out the output folder. mkarchiso needs root and loop devices.

# settings.env: the image name, registries, keyboard
set -a
# shellcheck source=../settings.env
source /src/settings.env
set +a

pacman -Syu --noconfirm --needed archiso jq containers-common

# --- The profile, with the values from settings.env filled in ---
profile=/profile
cp -a /src/installer/profile "$profile"
grep -rl '@IMAGE_NAME@' "$profile" | xargs sed -i "s|@IMAGE_NAME@|$IMAGE_NAME|g"

etc="$profile/airootfs/etc"

# Console keyboard and font: the same as the installed system's initramfs, so a disk passphrase
# is typed the same way at install and at unlock
printf 'KEYMAP=%s\nFONT=%s\n' "$CONSOLE_KEYMAP" "$CONSOLE_FONT" > "$etc/vconsole.conf"

# A plain HTTP registry: let podman in the live system pull from it (as base/04settings.sh)
if [[ "$REGISTRY_INSECURE" == "true" ]]; then
    install -Dm644 /dev/stdin "$etc/containers/registries.conf.d/50-local-registry.conf" <<EOF
[[registry]]
location = "$REGISTRY"
insecure = true
EOF
fi

# The installer's settings and image list: every flavor (a folder in flavors/, except template),
# each from the registry in settings.env and from ghcr.io, where GitHub Actions pushes it. The
# installed system updates from the one picked.
ghcr="ghcr.io/${GITHUB_REPO%%/*}"
ghcr=${ghcr,,}
flavors=()
{
    printf 'IMAGE_NAME=%q\n' "$IMAGE_NAME"
    printf 'REGISTRY_INSECURE=%q\nREGISTRY=%q\n' "$REGISTRY_INSECURE" "$REGISTRY"
    echo 'IMAGES=('
    for dir in /src/flavors/*/; do
        flavor=$(basename "$dir")
        [[ "$flavor" == template ]] && continue
        flavors+=("$flavor")
        case "$flavor" in
            kde) title="KDE Plasma" ;;
            gnome) title="GNOME" ;;
            deck) title="Steam Deck (CachyOS Handheld)" ;;
            htpc) title="HTPC (Plasma Bigscreen)" ;;
            server) title="Server (headless)" ;;
            cachyos) title="CachyOS KDE (x86-64-v3, GTX 10-series)" ;;
            *) title=${flavor^} ;;
        esac
        image="$IMAGE_NAME-$flavor"
        # The home registry is only listed when it isn't ghcr.io itself
        if [[ "${REGISTRY,,}" != "$ghcr" ]]; then
            printf '    %q\n' "$title (home registry)|$REGISTRY/$image:latest"
        fi
        printf '    %q\n' "$title (GitHub)|$ghcr/$image:latest"
    done
    echo ')'
} > "$etc/installer.conf"
cat "$etc/installer.conf"

bash /src/cosign-policy.sh "$profile/airootfs" /etc/containers/installer-policy.json "${flavors[@]}"

# Match the signature format used by the publication workflow.
curl -fsSL --retry 3 https://github.com/sigstore/cosign/releases/download/v2.6.3/cosign-linux-amd64 -o /tmp/cosign
echo '7c78a7f2efc00088bd788a758db6e0928e79f3e0eb83eb5d3c499ed98da4c4f4  /tmp/cosign' | sha256sum -c -
install -Dm755 /tmp/cosign "$profile/airootfs/usr/local/bin/cosign"

# --- The ISO ---
rm -rf /out/work
mkarchiso -v -w /out/work -o /out "$profile"
rm -rf /out/work
if [[ -n "${HOST_UID:-}" ]]; then
    chown "$HOST_UID:$HOST_UID" /out/*.iso
fi
ls -lh /out/*.iso
