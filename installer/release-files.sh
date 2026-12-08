#!/bin/bash
# Puts the files for a GitHub release of the installer ISO in a folder:
#   release-files.sh <iso> <empty folder> [part size in bytes]
# A GitHub release file must be under 2 GiB. A bigger ISO is split into parts, with scripts that
# join them again (Linux/macOS and Windows).
set -euo pipefail

iso=$1
out=$2
part_size=${3:-$((1900 * 1024 * 1024))}
name=$(basename "$iso")

mkdir -p "$out"
# The checksum of the whole ISO, also when it's split
(cd "$(dirname "$iso")" && sha256sum "$name") > "$out/SHA256SUMS"

if (($(stat -c %s "$iso") <= part_size)); then
    cp "$iso" "$out/"
    exit 0
fi

split -b "$part_size" -d "$iso" "$out/$name.part"
parts=("$out/$name".part*)
parts=("${parts[@]##*/}")

cat > "$out/recombine.sh" <<SCRIPT
#!/bin/sh
# Joins the parts into $name and checks it. Keep all the downloaded files in one folder.
set -e
cd "\$(dirname "\$0")"
cat ${parts[*]} > $name
if command -v sha256sum >/dev/null; then
    sha256sum -c SHA256SUMS
else
    shasum -a 256 -c SHA256SUMS
fi
SCRIPT

joined=$(printf '+"%s"' "${parts[@]}")
printf '%s\r\n' \
    '@echo off' \
    'cd /d "%~dp0"' \
    "copy /b ${joined:1} \"$name\" || exit /b 1" \
    'echo Compare this checksum with the one in SHA256SUMS:' \
    "certutil -hashfile \"$name\" SHA256" \
    'type SHA256SUMS' \
    'pause' > "$out/recombine.bat"
