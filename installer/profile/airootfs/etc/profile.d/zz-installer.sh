# shellcheck shell=sh
# tty1 logs in root automatically (getty@tty1 autologin.conf) and starts the installer.
# When it ends, a shell is left: "installer" starts it again. tty2 (Ctrl+Alt+F2) is a second
# root shell; the installer's log is /var/log/installer.log.
if [ "$(id -u)" = 0 ] && [ "$(tty)" = /dev/tty1 ] && [ -z "${INSTALLER_STARTED:-}" ]; then
    export INSTALLER_STARTED=1
    installer
fi
