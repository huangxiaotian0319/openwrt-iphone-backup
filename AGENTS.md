# openwrt-iphone-backup

iPhone / iPad backups to an OpenWrt router with libimobiledevice; LuCI page. User-facing description: README.md.

- `ibackup` single-file ucode command line (no other runtime). Every command prints JSON; the LuCI page and
  cron call nothing else. Paths can be redirected with `IBACKUP_HOME`, `IBACKUP_RUN`, `IBACKUP_LOCKDOWN`,
  `IBACKUP_SELF`, `IBACKUP_NETMUXD` (tests do).
- `luci/`: `menu.json`, `acl.json`, `iphone-backup.js` (LuCI JS view; it only runs `ibackup` through `fs.exec`).
  rpcd refuses `fs.exec` with an environment for LuCI sessions: the backup password is handed over in
  `/tmp/iphone-backup/password` (written with `fs.write`, removed by `ibackup` when read).
- `files/iphone-backup.init`: OpenWrt's usbmuxd keeps pairing records in `/etc/lockdown` (found on a real router;
  upstream uses `/var/lib/lockdown`, which is RAM here and is linked to `/etc/lockdown`); netmuxd must be given
  that directory. Runs
  netmuxd when installed. `install.sh` / `uninstall.sh` run on the router (BusyBox sh).
- Tests: `ucode tests/test.uc` on OpenWrt (the development router, or the rootfs container used in CI).
  `tests/fake/` are stand-ins for the libimobiledevice tools driven by a world directory (`$IBACKUP_FAKE`).
  BusyBox there may lack `timeout`, `nohup` and fractional `sleep`.
- ucode pitfalls met here: `map(list, trim)` passes the index as trim's second argument; reading `/proc/self/stat`
  with `fs.readfile` returns nothing (use `fs.readlink('/proc/self')`); regular expressions are POSIX
  (no lazy quantifiers); `delete` needs quotes as an object key.
- Never commit device identifiers, serial numbers or names of real devices; fixtures use made-up ones.
- No real device was available during development: keep README's "验证情况" section truthful when that changes.
