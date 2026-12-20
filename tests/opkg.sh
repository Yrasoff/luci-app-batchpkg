#!/bin/sh
set -eu
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
export d
mkdir -p "$d/bin" "$d/etc/init.d" "$d/www/luci-static/resources"
cat > "$d/bin/opkg" <<'STUB'
#!/bin/sh
echo "$*" >> "$d/log"
case "$*" in
 'status luci-app-batchpkg') exit 1 ;;
 list-installed) echo 'busybox - 1.36.1-r2' ;;
 list-upgradable) echo 'dnsmasq - 2.90-r4 - 2.93-r1' ;;
 list) echo 'htop - 3.2.2-r1 - Process monitor' ;;
 'info dnsmasq'|'status dnsmasq') echo 'Package: dnsmasq' ;;
 *) exit 99 ;;
esac
STUB
printf '#!/bin/sh\nexit 0\n' > "$d/etc/init.d/rpcd"
chmod +x "$d/bin/opkg" "$d/etc/init.d/rpcd"
echo "DISTRIB_RELEASE='24.10.4'
DISTRIB_ARCH='mipsel_24kc'" >"$d/etc/openwrt_release"
version=$(sed -n 's/^PKG_VERSION:=//p' Makefile)
sed -e '3d' -e "s|/tmp/|$d/tmp/|g;s|/bin/opkg|$d/bin/opkg|g;s|/etc/|$d/etc/|g;s|/usr/|$d/usr/|g;s|/www/|$d/www/|g" "versions/batchpkg-$version.sh" >"$d/install"
sh "$d/install"
helper="$d/usr/libexec/batchpkg"
"$helper" info | grep -q 'opkg.*24.10.4.*mipsel_24kc'
"$helper" installed | grep -q busybox
"$helper" updates | grep -q '2.90-r4 - 2.93-r1'
"$helper" catalog | grep -q htop
"$helper" localmeta dnsmasq | grep -q 'Package: dnsmasq'
"$helper" repometa dnsmasq | grep -q 'Package: dnsmasq'
cp "$d/log" "$d/before"
for cmd in apply refresh preview snapshot hold selfupdate schedule monitor; do
 if "$helper" "$cmd" upgrade dnsmasq 2>/dev/null; then exit 1; fi
done
if "$helper" localmeta --help; then exit 1; fi
cmp "$d/log" "$d/before"
sh "$d/install" remove
test ! -e "$helper"
echo "DISTRIB_RELEASE='23.05.5'" > "$d/etc/openwrt_release"
if sh "$d/install"; then exit 1; fi
test ! -e "$helper"
echo 'OPKG read-only and installer OK'
