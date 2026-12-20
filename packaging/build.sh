#!/bin/sh
# Build the same architecture-independent deployment tree for opkg and apk v3.
set -eu
cd "$(dirname "$0")/.."
case "${1:-}" in
	ipk|apk) format=$1 ;;
	*) echo 'usage: sh packaging/build.sh ipk|apk [version]' >&2; exit 2 ;;
esac
name=luci-app-iphone-backup
version=$(sed -n "s/^const VERSION = '\\([0-9.]*\\)';$/\\1/p" ibackup)
if ! printf '%s\n' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' ||
   [ "$version" != "${2:-$version}" ] ||
   [ "$version" != "$(awk '/^## / {print $2; exit}' CHANGELOG.md)" ]; then
	echo 'Release version, ibackup and CHANGELOG.md must agree' >&2
	exit 1
fi
deps='ucode ucode-mod-fs ucode-mod-uloop libimobiledevice-utils usbmuxd luci-base rpcd-mod-file curl ca-bundle'
description='Back up iPhones and iPads to an attached disk with libimobiledevice, a LuCI page and scheduled jobs.'
umask 022
export COPYFILE_DISABLE=1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
data=$work/data
control=$work/control
mkdir -p "$data/opt/iphone-backup" "$data/etc/init.d" "$data/lib/upgrade/keep.d" "$data/usr/bin" \
	"$data/usr/share/luci/menu.d" "$data/usr/share/rpcd/acl.d" "$data/www/luci-static/resources/view" "$control" dist
# Never package personal backups, settings, pairing records or the optional CPU-specific netmuxd.
cp ibackup "$data/opt/iphone-backup/ibackup"
ln -s /opt/iphone-backup/ibackup "$data/usr/bin/ibackup"
cp files/iphone-backup.init "$data/etc/init.d/iphone-backup"
cp files/iphone-backup.keep "$data/lib/upgrade/keep.d/iphone-backup"
cp luci/menu.json "$data/usr/share/luci/menu.d/$name.json"
cp luci/acl.json "$data/usr/share/rpcd/acl.d/$name.json"
cp luci/iphone-backup.js "$data/www/luci-static/resources/view/iphone-backup.js"
chmod 700 "$data/opt/iphone-backup"
chmod 755 "$data/opt/iphone-backup/ibackup" "$data/etc/init.d/iphone-backup"
cp packaging/preinst packaging/postinst packaging/prerm "$control/"
chmod 755 "$control/preinst" "$control/postinst" "$control/prerm"

if [ "$format" = apk ]; then
	out="dist/$name-$version.apk"
	digest=$(sha256sum "$data/etc/init.d/iphone-backup")
	sed "s/^expected_init=\$/expected_init=${digest%% *}/" packaging/postinst > "$control/postinst"
	apk mkpkg --info "name:$name" --info "version:$version" --info 'arch:noarch' \
		--info "description:$description" --info 'license:MIT' --info "depends:$deps" \
		--script "pre-install:$control/preinst" --script "pre-upgrade:$control/preinst" \
		--script "post-install:$control/postinst" --script "post-upgrade:$control/postinst" \
		--script "pre-deinstall:$control/prerm" --files "$data" --output "$out"
	apk verify --allow-untrusted "$out" >/dev/null
	apk adbdump --allow-untrusted "$out" | awk -v v="$version" '/^  version:/ {ok=($2==v)} END {exit !ok}'
else
	out="dist/${name}_${version}_all.ipk"
	cat >"$control/control" <<EOF
Package: $name
Version: $version
Depends: $(printf '%s' "$deps" | sed 's/ /, /g')
License: MIT
Section: luci
Architecture: all
Installed-Size: $(du -sk "$data" | cut -f1)
Maintainer: huangxiaotian0319
Description: $description
EOF
	case "$(tar --version 2>/dev/null)" in
		*bsdtar*) set -- --uid 0 --gid 0 --uname root --gname root ;;
		*GNU*) set -- --owner=0 --group=0 --numeric-owner ;;
		*) [ "$(id -u):$(id -g)" = 0:0 ] || { echo 'build as root or use GNU tar or bsdtar' >&2; exit 1; }; set -- ;;
	esac
	tar "$@" -C "$data" -czf "$work/data.tar.gz" .
	tar "$@" -C "$control" -czf "$work/control.tar.gz" ./control ./preinst ./postinst ./prerm
	echo 2.0 > "$work/debian-binary"
	tar "$@" -C "$work" -czf "$out" ./debian-binary ./control.tar.gz ./data.tar.gz
fi
echo "$out"
