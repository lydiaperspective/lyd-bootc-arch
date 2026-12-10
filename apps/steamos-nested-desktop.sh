#!/usr/bin/bash
set -euo pipefail

# Run a separate Plasma Wayland session inside the current gamescope session.
# This is intended to be launched from Steam Game Mode.
unset LD_PRELOAD
unset XDG_DESKTOP_PORTAL_DIR XDG_SEAT_PATH XDG_SESSION_PATH

: "${XDG_RUNTIME_DIR:?This launcher must run inside a graphical user session}"
: "${DISPLAY:=:0}"

nested_runtime="${XDG_RUNTIME_DIR}/nested_plasma"

cleanup() {
    if [[ -d $nested_runtime ]]; then
        # Flush any FUSE mounts created by applications in the nested session.
        umount --recursive "$nested_runtime" 2>/dev/null || true
        rm -rf -- "$nested_runtime"
    fi
}

trap cleanup EXIT
cleanup
install -d -m 0700 "$nested_runtime"

# Share the parent session's audio sockets with nested Plasma.
if [[ -S "$XDG_RUNTIME_DIR/pulse/native" ]]; then
    install -d -m 0700 "$nested_runtime/pulse"
    ln -s "$XDG_RUNTIME_DIR/pulse/native" "$nested_runtime/pulse/native"
fi

for socket in "$XDG_RUNTIME_DIR"/pipewire-*; do
    [[ -e "$socket" ]] || continue
    ln -s "$socket" "$nested_runtime/"
done

# Match the nested desktop to the resolution gamescope is currently exposing.
resolution=$(xdpyinfo -display "$DISPLAY" 2>/dev/null | awk '/dimensions:/{print $2; exit}')
if [[ ! "$resolution" =~ ^[0-9]+x[0-9]+$ ]]; then
    echo "Could not determine the gamescope display resolution from $DISPLAY." >&2
    exit 1
fi
width="${resolution%x*}"
height="${resolution#*x}"

# Plasma starts KWin through PATH; wrap it to request a window sized to gamescope.
install -d -m 0700 "$nested_runtime/bin"
cat > "$nested_runtime/bin/kwin_wayland_wrapper" <<EOF
#!/bin/sh
exec /usr/bin/kwin_wayland_wrapper --width="$width" --height="$height" --no-lockscreen "\$@"
EOF
chmod 0700 "$nested_runtime/bin/kwin_wayland_wrapper"

export PATH="$nested_runtime/bin:$PATH"
export XDG_RUNTIME_DIR="$nested_runtime"

dbus-run-session startplasma-wayland
