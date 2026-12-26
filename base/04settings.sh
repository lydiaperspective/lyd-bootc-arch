#!/bin/bash
set -ouex pipefail

# Apply settings.env: language, keyboard, timezone and the registry installs update from.
# build.sh has already loaded the settings into the environment.

# Locales: generate LOCALE and EXTRA_LOCALES, and make LOCALE the system language
for name in $LOCALE $EXTRA_LOCALES; do
    sed -i "s/^#\(${name//./\\.} \)/\1/" /etc/locale.gen
    # Stop on a misspelled locale instead of silently leaving it out
    grep -q "^${name//./\\.} " /etc/locale.gen
done
locale-gen
echo "LANG=$LOCALE" > /etc/locale.conf

# Text console: the keyboard layout (kbd name) and the font, from settings.env. The initramfs
# (finish/02initramfs.sh) takes both from here, so the disk unlock prompt uses them too.
# Stop on a misspelled font instead of silently falling back to the tiny kernel font
ls /usr/share/kbd/consolefonts/"$CONSOLE_FONT".* >/dev/null
printf 'KEYMAP=%s\nFONT=%s\n' "$CONSOLE_KEYMAP" "$CONSOLE_FONT" > /etc/vconsole.conf

# Keyboard for the login screen and the desktop, both read through localed
# (same file "localectl set-x11-keymap" writes)
install -Dm644 /dev/stdin /etc/X11/xorg.conf.d/00-keyboard.conf <<EOF
Section "InputClass"
        Identifier "system-keyboard"
        MatchIsKeyboard "on"
        Option "XkbLayout" "$KEYBOARD_LAYOUT"
        Option "XkbModel" "pc105"
EndSection
EOF

# Timezone. Without it, systemd-firstboot asks for one on the console at first boot
ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime

# A plain HTTP registry: let podman and bootc pull from it without TLS
if [[ "$REGISTRY_INSECURE" == "true" ]]; then
    install -Dm644 /dev/stdin /etc/containers/registries.conf.d/50-local-registry.conf <<EOF
[[registry]]
location = "$REGISTRY"
insecure = true
EOF
fi

# Keep the vendor policy in /usr. Local admin policy overrides take priority.
bash /ctx/cosign-policy.sh / /usr/share/containers/policy.json "$FLAVOR"
rm -f /etc/containers/policy.json
