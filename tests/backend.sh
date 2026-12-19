#!/bin/sh
set -eu
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
export PATH="$d:$PATH" d
sed -e "s|^state=.*|state=$d/state|" -e "s|^prefs=.*|prefs=$d/prefs|" -e "s|^holds=.*|holds=$d/holds|" root/usr/libexec/batchpkg > "$d/helper"
cat > "$d/apk" <<'MOCK'
#!/bin/sh
case "$1" in
 info) exit 1 ;;
 --simulate)
    echo "After this operation, ${SIZE:-53} KiB of additional disk space will be used."
    echo "( 1/1) ${ACTION:-Upgrading} ${PKG:-app} (1 -> ${VERSION:-2})"
    exit "${FAIL:-0}" ;;
 query) echo '[]' ;;
 upgrade|add) echo "$*" >> "$d/changed"; exit "${RESULT:-0}" ;;
esac
MOCK
cat > "$d/sysupgrade" <<'MOCK'
#!/bin/sh
[ "${BAD:-0}" = 0 ] || exit 1
tar -czf "$2" -C "$d" helper
MOCK
echo '#!/bin/sh
echo "disk 65536 0 65536 0% /"' > "$d/df"
echo '#!/bin/sh
echo "${ABI:-$(uname -r)~test}"' > "$d/jsonfilter"
for cmd in sleep ubus pidof ip iw nslookup;do echo '#!/bin/sh
exit 0' > "$d/$cmd"; done
chmod +x "$d"/*
check() {
 expected=$1; shift
 out=$("$d/helper" "$@")
 echo "$out" | grep -qx "BATCHPKG_STATUS=$expected" || { echo "$* failed $out"; exit 1; }
}
check 2 apply upgrade
check 2 apply add --force
check 2 hold '../test'
check 0 hold app
check 1 preview upgrade app
check 1 preview upgrade other
check 0 unhold app
SIZE=65000 check 1 preview upgrade app
FAIL=5 check 5 preview upgrade app
ACTION=Purging check 1 preview upgrade app
PKG=kernel check 1 preview upgrade app
PKG=kmod-test ABI=wrong check 1 preview upgrade kmod-test
PKG=kmod-test check 0 preview upgrade kmod-test
check 1 apply upgrade app
check 0 preview upgrade app
VERSION=3 check 1 apply upgrade app
BAD=1 check 1 apply upgrade app
test ! -f "$d/changed"
check 0 preview upgrade app
check 0 apply upgrade app
check 1 apply upgrade app
test "$(cat "$d/changed")" = 'upgrade app'
test "$(stat -c %a "$d/state/config.tar.gz")" = 600
check 0 preview add app
RESULT=7 check 7 apply add app
grep -q 'apply код=7' "$d/state/history"
echo 'backend tests OK'
SIZE=0 check 0 preview upgrade app
grep -q 'Дополнительно по APK: 0 КиБ' <<END
$out
END
check 2 settings 0 stable
check 2 settings 4 other
check 0 settings 64 development
check 1 preview upgrade app
check 0 settings 4 stable
PKG=kmod-test check 1 preview upgrade app
check 0 snapshot
"$d/helper" download | tar -tzf - | grep -q helper
cat > "$d/wget" <<'MOCK'
#!/bin/sh
case "$6" in
 */channels/stable.txt) echo "$LATEST $HASH" > "$5" ;;
 */batchpkg-*.sh) cp "$d/future" "$5" ;;
 *) exit 1 ;;
esac
MOCK
chmod +x "$d/wget"
echo 'echo updated > "$d/done"' > "$d/future"
export HASH=$(sha256sum "$d/future" | cut -d' ' -f1) LATEST=0.4.1
check 0 check
check 1 selfupdate 0.4.1 incorrect
LATEST=0.3.1 check 1 selfupdate 0.3.1 "$HASH"
echo '#' >> "$d/future"
check 1 selfupdate 0.4.1 "$HASH"
test ! -f "$d/done"
sed -i '$d' "$d/future"
check 0 selfupdate 0.4.1 "$HASH"
grep -q updated "$d/done"
echo '0.4 tests OK'
