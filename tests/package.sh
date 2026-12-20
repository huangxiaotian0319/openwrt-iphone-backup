#!/bin/sh
# Exercise the installed hooks with a private cron, fake services and made-up records.
set -eu
cd "$(dirname "$0")/.."
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
export IBACKUP_HOME="$t/app" IBACKUP_RUN="$t/run" IBACKUP_FAKE="$t/world" IBACKUP_SELF="$t/app/ibackup"
export IBACKUP_LOCKDOWN="$t/persistent" PATH="$PWD/tests/fake:$PATH"
[ "$(command -v crontab)" = "$PWD/tests/fake/crontab" ]
mkdir -p "$IBACKUP_HOME" "$IBACKUP_RUN" "$IBACKUP_FAKE" "$t/services" "$t/disk" "$t/volatile" "$IBACKUP_LOCKDOWN"
cp ibackup "$IBACKUP_SELF"
printf 'disk data\n' > "$t/disk/keep"
printf 'old history\n' > "$IBACKUP_HOME/history.jsonl"
printf '{"auto":true,"hour":2,"minute":15,"dir":"%s/disk"}\n' "$t" > "$IBACKUP_HOME/config.json"
echo '0 8 * * * another-program' > "$IBACKUP_FAKE/crontab"
touch "$IBACKUP_FAKE/usbmuxd" "$IBACKUP_FAKE/netmuxd" "$IBACKUP_HOME/netmuxd"
chmod 755 "$IBACKUP_HOME/netmuxd"
echo 'newer' > "$IBACKUP_LOCKDOWN/same.plist"
echo 'older' > "$t/volatile/same.plist"
echo 'other' > "$t/volatile/other.plist"
mkdir "$IBACKUP_HOME/lockdown"
echo 'legacy' > "$IBACKUP_HOME/lockdown/legacy.plist"
(
	. ./files/iphone-backup.init
	STORE=$IBACKUP_LOCKDOWN VOLATILE=$t/volatile HOME_DIR=$IBACKUP_HOME
	cp() { return 1; }
	if persist; then exit 1; fi
	[ -f "$VOLATILE/other.plist" ] && [ ! -L "$VOLATILE" ]
	[ -f "$HOME_DIR/lockdown/legacy.plist" ]
	unset -f cp
	persist
	persist
	[ "$(readlink "$VOLATILE")" = "$STORE" ]
	[ "$(cat "$STORE/same.plist")" = newer ]
	[ "$(cat "$STORE/other.plist")" = other ]
	[ "$(cat "$STORE/legacy.plist")" = legacy ]
	[ "$(cat "$VOLATILE".previous.*/records/same.plist)" = older ]
)
echo 'PASS: failed copy keeps originals, migration and repeated start preserve current pairing records'
for f in preinst postinst prerm; do
	sed -e "s|/opt/iphone-backup|$IBACKUP_HOME|g" -e "s|/tmp/iphone-backup|$IBACKUP_RUN|g" \
		-e "s|/var/lib/lockdown|$t/volatile|g" -e "s|/etc/init.d|$t/services|g" "packaging/$f" > "$t/$f"
done
cat > "$t/services/iphone-backup" <<'EOF'
#!/bin/sh
echo "$1" >> "$IBACKUP_FAKE/services"
case "$1" in
	enabled) test -f "$IBACKUP_FAKE/enabled" ;;
	enable) touch "$IBACKUP_FAKE/enabled" ;;
	disable) rm "$IBACKUP_FAKE/enabled" ;;
esac
EOF
chmod 755 "$t/services/iphone-backup"
sha256sum "$IBACKUP_HOME/config.json" "$IBACKUP_HOME/history.jsonl" "$IBACKUP_HOME/netmuxd" \
	"$IBACKUP_LOCKDOWN"/*.plist "$t/disk/keep" > "$t/before"
touch "$IBACKUP_FAKE/idevicebackup2"
if sh "$t/preinst" >/dev/null 2>&1 || sh "$t/prerm" >/dev/null 2>&1; then exit 1; fi
rm "$IBACKUP_FAKE/idevicebackup2"
sh "$t/preinst"
sh "$t/postinst" configure
sh "$t/prerm" upgrade
sh "$t/preinst" upgrade
sh "$t/postinst" 0.2.0 0.1.2
[ "$(grep -c ' auto .*# iphone-backup$' "$IBACKUP_FAKE/crontab")" = 1 ]
[ "$(grep -c '^start$' "$IBACKUP_FAKE/services")" = 1 ]
sh "$t/prerm" remove
[ "$(cat "$IBACKUP_FAKE/crontab")" = '0 8 * * * another-program' ]
[ ! -e "$IBACKUP_FAKE/enabled" ]
sh "$t/postinst" configure
[ "$(grep -c ' auto .*# iphone-backup$' "$IBACKUP_FAKE/crontab")" = 1 ]
sha256sum -c "$t/before" >/dev/null
[ ! -e "$IBACKUP_FAKE/calls" ] && [ ! -e "$IBACKUP_FAKE/curl.log" ]
echo 'PASS: busy guard, install, upgrade, removal and reinstall preserve data and the other cron job'
