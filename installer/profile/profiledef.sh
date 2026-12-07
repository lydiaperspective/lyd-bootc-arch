#!/usr/bin/env bash
# shellcheck disable=SC2034
# The installer ISO, from archiso's releng and baseline profiles. build.sh fills in @IMAGE_NAME@
# from settings.env.

iso_name="@IMAGE_NAME@-installer"
iso_label="INSTALLER_$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y%m)"
iso_publisher="@IMAGE_NAME@"
iso_application="@IMAGE_NAME@ installer"
iso_version="$(date --date="@${SOURCE_DATE_EPOCH:-$(date +%s)}" +%Y.%m.%d)"
install_dir="arch"
# UEFI only: the installed system boots with systemd-boot, which needs UEFI anyway
bootmodes=('uefi.systemd-boot')
pacman_conf="pacman.conf"
airootfs_image_type="squashfs"
airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '19' '-b' '1M')
file_permissions=(
  ["/etc/shadow"]="0:0:400"
  ["/usr/local/bin/installer"]="0:0:755"
)
