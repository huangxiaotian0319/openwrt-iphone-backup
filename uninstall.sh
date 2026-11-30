#!/bin/sh
# Remove iPhone backup from the router. Backups on the disk are never touched.
#   sh uninstall.sh [--purge]     --purge also removes settings and history
set -eu
HOME_DIR=/opt/iphone-backup
PURGE=0
[ "${1:-}" != --purge ] || PURGE=1
if [ -x "$HOME_DIR/ibackup" ]; then
  "$HOME_DIR/ibackup" cancel >/dev/null 2>&1 || :
  "$HOME_DIR/ibackup" set auto=false >/dev/null 2>&1 || :
fi
if [ -x /etc/init.d/iphone-backup ]; then
  /etc/init.d/iphone-backup stop 2>/dev/null || :
  /etc/init.d/iphone-backup disable 2>/dev/null || :
fi
rm -f /etc/init.d/iphone-backup /usr/bin/ibackup /lib/upgrade/keep.d/iphone-backup
rm -f /usr/share/luci/menu.d/luci-app-iphone-backup.json /usr/share/rpcd/acl.d/luci-app-iphone-backup.json /www/luci-static/resources/view/iphone-backup.js
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache /tmp/iphone-backup
/etc/init.d/rpcd reload >/dev/null 2>&1 || :
rm -f "$HOME_DIR/ibackup" "$HOME_DIR/netmuxd"
if [ "$PURGE" = 1 ]; then
  [ ! -L /var/lib/lockdown ] || rm -f /var/lib/lockdown
  rm -rf "$HOME_DIR"
  echo 'Removed the program, settings and history. Backups and the pairing records of usbmuxd (/etc/lockdown) were left in place.'
else
  echo "Removed the program. Settings stay in $HOME_DIR; backups and pairing records were left in place."
fi
