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
 update) exit 0 ;;
 '--noaction upgrade luci-app-vantage luci-app-vantage-aps luci-app-vantage-traffic')
    for pkg in luci-app-vantage luci-app-vantage-aps luci-app-vantage-traffic; do
      echo "Upgrading $pkg on root from 1.3.9-r1 to 1.4.1-r1..."
      echo "Downloading https://anothadev.github.io/luci-theme-vantage/24.10/${pkg}_1.4.1-r1_all.ipk"
      if [ "$pkg" != luci-app-vantage ]; then
        echo "Upgrading luci-app-vantage on root from 1.3.9-r1 to ${NEXT:-1.4.1-r1}..."
      fi
    done ;;
 'info luci-app-vantage'*) echo 'Version: 1.4.1-r1'; echo 'Size: 1024' ;;
 'upgrade luci-app-vantage luci-app-vantage-aps luci-app-vantage-traffic') touch "$d/upgraded" ;;
 '--noaction install htop')
    echo 'Installing htop (1) to root...'
    case "$BAD" in
      dependency) echo 'Installing kmod-test (1) to root...' ;;
      unknown) echo 'unexpected output' ;;
    esac
    exit 0 ;;
 'info htop')
    echo 'Version: 1'
    if [ "$BAD" = space ]; then echo 'Size: 9999999999'; else echo 'Size: 2048'; fi
    if [ "$BAD" = essential ]; then echo 'Essential: yes'; fi ;;
 'install htop') touch "$d/committed";exit 0 ;;
 list-installed) echo 'busybox - 1.36.1-r2'
    if [ -f "$d/upgraded" ]; then
      for pkg in luci-app-vantage luci-app-vantage-aps luci-app-vantage-traffic; do echo "$pkg - 1.4.1-r1"; done
    fi ;;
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
printf '#!/bin/sh\nexit 1\n' >"$d/bin/sysupgrade"
chmod +x "$d/bin/sysupgrade"
export PATH="$d/bin:$PATH"
sh "$d/install"
helper="$d/usr/libexec/batchpkg"
"$helper" info | grep -q 'opkg.*24.10.4.*mipsel_24kc'
"$helper" installed | grep -q busybox
"$helper" updates | grep -q '2.90-r4 - 2.93-r1'
"$helper" catalog | grep -q htop
"$helper" localmeta dnsmasq | grep -q 'Package: dnsmasq'
"$helper" repometa dnsmasq | grep -q 'Package: dnsmasq'
mkdir -p "$d/usr/lib/opkg"
echo baseline >"$d/usr/lib/opkg/status"
export PATH="$d/bin:$PATH"
cat > "$d/bin/sysupgrade" <<'STUB'
#!/bin/sh
[ "${FAIL_BACKUP:-0}" = 0 ] || exit 1
tar -czf - -C "$d" log
STUB
chmod +x "$d/bin/sysupgrade"
check(){
 expected=$1;shift
 result=$("$helper" "$@")
 echo "$result" | grep -qx "BATCHPKG_STATUS=$expected" || { echo "$* $result";exit 1; }
}
plan(){
 check 0 preview add htop
 token=$(echo "$result" | awk 'NR==1 {print $2}')
 test "${#token}" = 64
}
cp "$d/log" "$d/before"
for pkg in busybox dnsmasq rpcd wpad-basic-mbedtls kmod-test kernel opkg luci-app-batchpkg; do
 check 1 preview upgrade "$pkg"
done
check 2 preview add --help
check 2 preview add a.ipk
check 2 preview add htop htop
check 1 apply stale add htop
for cmd in snapshot hold selfupdate schedule monitor; do
 if "$helper" "$cmd" upgrade dnsmasq 2>/dev/null; then exit 1; fi
done
if "$helper" localmeta --help; then exit 1; fi
cmp "$d/log" "$d/before"
check 0 refresh
BAD=dependency check 1 preview add htop
BAD=unknown check 1 preview add htop
BAD=essential check 1 preview add htop
BAD=space check 1 preview add htop
plan
echo changed >>"$d/usr/lib/opkg/status"
check 1 apply "$token" add htop
plan
FAIL_BACKUP=1 check 1 apply "$token" add htop
test ! -f "$d/committed"
plan
check 1 apply "$token" add htop
echo "$result" | grep -q 'Changes may be partial'
test -f "$d/committed"
"$helper" download | tar -tzf - | grep -q log
check 1 apply "$token" add htop
set -- upgrade luci-app-vantage luci-app-vantage-aps luci-app-vantage-traffic
NEXT=1.5.0-r1 check 1 preview "$@"
check 0 preview "$@"
echo "$result" | grep -q '^OPKG .* 3 204 '
test "$(echo "$result" | grep -c '^luci-app-vantage ')" = 1
token=$(echo "$result" | awk 'NR==1 {print $2}')
"$helper" download >"$d/previous"
check 2 settings backup invalid
check 1 preview no-backup "$@"
check 0 preview "$@"
check 0 settings backup off
check 1 apply "$token" no-backup "$@"
test ! -f "$d/upgraded"
check 1 preview "$@"
check 0 preview no-backup "$@"
token=$(echo "$result" | awk 'NR==1 {print $2}')
FAIL_BACKUP=1 check 0 apply "$token" no-backup "$@"
test -f "$d/upgraded"
"$helper" download | cmp - "$d/previous"
check 0 settings backup on
check 1 preview no-backup "$@"
sh "$d/install" remove
test ! -e "$helper"
echo "DISTRIB_RELEASE='23.05.5'" > "$d/etc/openwrt_release"
if sh "$d/install"; then exit 1; fi
test ! -e "$helper"
echo 'OPKG transaction safeguards and installer OK'
