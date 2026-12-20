#!/bin/sh
# Install or update iPhone backup on an OpenWrt / iStoreOS router (BusyBox sh). Run it on the router
# from a copy of this repository:
#   sh install.sh [--dir /mnt/disk/iphone-backup] [--netmuxd <binary>] [--no-luci]
# --dir      where backups are stored (a mounted disk). Can also be set later on the LuCI page.
# --netmuxd  a netmuxd binary built for this router (see README, "Wi-Fi 备份"); enables Wi-Fi backup.
# Settings, history, pairing records and backups of an existing installation are kept.
set -eu
SRC=$(cd "$(dirname "$0")" && pwd)
HOME_DIR=/opt/iphone-backup
DIR='' NETMUXD='' LUCI=1
say() { printf '%s\n' "$*"; }
die() { say "ABORT: $*"; exit 1; }
while [ $# -gt 0 ]; do
  case "$1" in
    --dir) DIR=${2:?--dir needs a value}; shift 2;;
    --netmuxd) NETMUXD=${2:?--netmuxd needs a file}; shift 2;;
    --no-luci) LUCI=0; shift;;
    *) echo "unknown option $1" >&2; exit 2;;
  esac
done
[ -z "$NETMUXD" ] || [ -f "$NETMUXD" ] || die "$NETMUXD does not exist"
PKG=luci-app-iphone-backup
managed=0
if { command -v apk >/dev/null && apk info -e "$PKG" >/dev/null 2>&1; } ||
   { command -v opkg >/dev/null && opkg status "$PKG" 2>/dev/null | grep -q '^Status: .* installed$'; }; then
  managed=1
  [ -n "$NETMUXD" ] || die 'already package-managed: upgrade with apk or opkg'
fi

command -v ucode >/dev/null || die 'ucode is not installed (it comes with LuCI on OpenWrt 22.03 and later)'
ucode -e 'import * as fs from "fs"; import * as uloop from "uloop";' 2>/dev/null \
  || die 'the ucode modules fs and uloop are needed (packages ucode-mod-fs, ucode-mod-uloop)'
if ! command -v idevicebackup2 >/dev/null || ! command -v usbmuxd >/dev/null; then
  say 'installing libimobiledevice-utils and usbmuxd'
  if command -v apk >/dev/null; then apk add libimobiledevice-utils usbmuxd
  elif command -v opkg >/dev/null; then opkg update && opkg install libimobiledevice-utils usbmuxd
  else die 'install libimobiledevice-utils and usbmuxd first'; fi
fi
for tool in idevice_id ideviceinfo idevicepair idevicebackup2 start-stop-daemon; do
  command -v "$tool" >/dev/null || die "$tool is missing"
done

sh "$SRC/packaging/preinst"
mkdir -p "$HOME_DIR"
chmod 700 "$HOME_DIR"
if [ -n "$NETMUXD" ]; then
  # a binary for another C library or a newer CPU would fail here rather than at boot
  cp "$NETMUXD" "$HOME_DIR/netmuxd.new"
  chmod 755 "$HOME_DIR/netmuxd.new"
  "$HOME_DIR/netmuxd.new" --help >/dev/null 2>&1 || { rm -f "$HOME_DIR/netmuxd.new"; die 'this netmuxd binary does not run on this router (wrong C library or CPU)'; }
  mv "$HOME_DIR/netmuxd.new" "$HOME_DIR/netmuxd"
  export IBACKUP_RESTART_NETMUXD=1
fi
if [ "$managed" = 1 ]; then
  # Installing the optional binary must not replace files owned by apk/opkg.
  /etc/init.d/iphone-backup restart
  exit 0
fi
cp "$SRC/ibackup" "$HOME_DIR/ibackup.new"
chmod 755 "$HOME_DIR/ibackup.new"
mv "$HOME_DIR/ibackup.new" "$HOME_DIR/ibackup"
ln -sf "$HOME_DIR/ibackup" /usr/bin/ibackup
cp "$SRC/files/iphone-backup.init" /etc/init.d/iphone-backup
chmod 755 /etc/init.d/iphone-backup
# keep settings and pairings across firmware upgrades
if [ -d /lib/upgrade/keep.d ]; then
  cp "$SRC/files/iphone-backup.keep" /lib/upgrade/keep.d/iphone-backup
fi
if [ "$LUCI" = 1 ]; then
  [ -d /usr/share/luci/menu.d ] || die 'LuCI is not installed here; rerun with --no-luci'
  mkdir -p /usr/share/rpcd/acl.d /www/luci-static/resources/view
  cp "$SRC/luci/menu.json" /usr/share/luci/menu.d/luci-app-iphone-backup.json
  cp "$SRC/luci/acl.json" /usr/share/rpcd/acl.d/luci-app-iphone-backup.json
  cp "$SRC/luci/iphone-backup.js" /www/luci-static/resources/view/iphone-backup.js
fi
sh "$SRC/packaging/postinst"
if [ -n "$DIR" ]; then
  "$HOME_DIR/ibackup" set "dir=$DIR" >/dev/null || die "could not use $DIR as the backup directory"
fi
say "Installed ibackup $("$HOME_DIR/ibackup" version | sed 's/.*"version": *"\([^"]*\)".*/\1/')."
[ "$LUCI" = 0 ] || say 'LuCI: 服务 → iPhone 备份 (log in again if the menu entry is missing).'
say 'Next: plug the iPhone into a USB port of the router, unlock it and tap "Trust".'
