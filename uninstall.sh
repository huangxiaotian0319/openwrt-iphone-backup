#!/bin/sh
# Remove iPhone backup from the router. Backups on the disk are never touched.
#   sh uninstall.sh [--purge]     --purge also removes settings and history
set -eu
HOME_DIR=/opt/iphone-backup
SRC=$(cd "$(dirname "$0")" && pwd)
PURGE=0
[ "${1:-}" != --purge ] || PURGE=1
PKG=luci-app-iphone-backup
if { command -v apk >/dev/null && apk info -e "$PKG" >/dev/null 2>&1; } ||
   { command -v opkg >/dev/null && opkg status "$PKG" 2>/dev/null | grep -q '^Status: .* installed$'; }; then
  echo 'Package-managed installation: use apk del or opkg remove luci-app-iphone-backup.' >&2
  exit 1
fi
sh "$SRC/packaging/prerm"
rm -f /etc/init.d/iphone-backup /usr/bin/ibackup /lib/upgrade/keep.d/iphone-backup
rm -f /usr/share/luci/menu.d/luci-app-iphone-backup.json /usr/share/rpcd/acl.d/luci-app-iphone-backup.json /www/luci-static/resources/view/iphone-backup.js
/etc/init.d/rpcd reload >/dev/null 2>&1 || :
rm -f "$HOME_DIR/ibackup"
if [ "$PURGE" = 1 ]; then
  rm -f "$HOME_DIR/config.json" "$HOME_DIR/history.jsonl"
  echo 'Removed the program, settings and history. Backups and the pairing records of usbmuxd (/etc/lockdown) were left in place.'
else
  echo "Removed the program. Settings stay in $HOME_DIR; backups and pairing records were left in place."
fi
