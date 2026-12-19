#!/bin/sh
set -eu
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
export PATH="$d:$PATH" d
sed -e "s|^state=.*|state=$d/state|" -e "s|^holds=.*|holds=$d/holds|" root/usr/libexec/batchpkg > "$d/helper"
cat > "$d/apk" <<'MOCK'
#!/bin/sh
case "$1" in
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
for cmd in sleep ubus pidof ip iw;do echo '#!/bin/sh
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
