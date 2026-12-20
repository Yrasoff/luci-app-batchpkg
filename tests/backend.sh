#!/bin/sh
set -eu
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
export PATH="$d:$PATH" d
sed -e "s|^telegram=.*|telegram=$d/telegram|" -e "s|^cron_service=.*|cron_service=$d/cron-service|" -e "s|^cron_dir=.*|cron_dir=$d/cron|" -e "s|^admin_key=.*|admin_key=$d/admin.pub|" -e "s|^release_key=.*|release_key=$d/release.pub|" -e "s|^destination=.*|destination=$d/destination|" -e "s|^mounts=.*|mounts=$d/mounts|" -e "s|^state=.*|state=$d/state|" -e "s|^prefs=.*|prefs=$d/prefs|" -e "s|^holds=.*|holds=$d/holds|" root/usr/libexec/batchpkg > "$d/helper"
cat > "$d/apk" <<'MOCK'
#!/bin/sh
case "$1" in
 info) [ "$3" = app ] || exit 1 ;;
 --simulate)
    echo "After this operation, ${SIZE:-53} KiB of additional disk space will be used."
    case "$3" in
      del|fix)
       if [ "$3" = del ]; then verb=Purging; else verb=Reinstalling; fi
       echo "(1/1) ${ACTION:-$verb} ${PKG:-app} (${VERSION:-1})"
       if [ -n "${EXTRA:-}" ]; then echo '(2/2) Purging dependency (1)'; fi ;;
      *) echo "( 1/1) ${ACTION:-Upgrading} ${PKG:-app} (1 -> ${VERSION:-2})" ;;
    esac
    exit "${FAIL:-0}" ;;
 update) exit "${SCANFAIL:-0}" ;;
 query) echo "$*" >>"$d/queries"; if [ "${SCANNING:-0}" = 1 ] && [ "$6" = --upgradable ]; then echo '[{}]'; exit; fi; if [ "$3" = name,version ] && [ "$6" = --installed ]; then echo '[{"name":"app","version":"1"}]'; exit; fi; echo '[]' ;;
 upgrade|add|del|fix) echo "$*" >> "$d/changed"; exit "${RESULT:-0}" ;;
esac
MOCK
cat > "$d/sysupgrade" <<'MOCK'
#!/bin/sh
[ "${BAD:-0}" = 0 ] || exit 1
[ "$1" = -k ] || exit 1
tar -czf "$3" -C "$d" helper
MOCK
echo '#!/bin/sh
echo "disk 65536 0 65536 0% /"' > "$d/df"
echo '#!/bin/sh
if [ "$1" = -i ]; then printf "%s\n" extra0 extra1 active;exit;fi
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
if "$d/helper" repometa --help; then exit 1; fi
"$d/helper" localmeta app | grep '"protected":false' >/dev/null
"$d/helper" localmeta busybox | grep '"protected":true' >/dev/null
"$d/helper" repometa app | grep -q '[][]'
check 2 preview del app other
check 2 preview fix --force
check 1 preview del busybox
check 1 preview del missing
check 0 hold app
check 1 preview del app
check 0 unhold app
EXTRA=yes check 1 preview del app
PKG=other check 1 preview del app
ACTION=Purging check 1 preview fix app
ACTION=Upgrading check 1 preview fix app
check 0 preview del app
VERSION=3 check 1 apply del app
BAD=1 check 1 apply del app
check 1 apply fix app
test "$(wc -l < "$d/changed")" = 2
check 0 preview fix app
check 0 apply fix app
test "$(tail -1 "$d/changed")" = 'fix --reinstall app'
check 0 preview del app
check 0 apply del app
test "$(tail -1 "$d/changed")" = 'del app'
check 1 apply del app
check 0 refresh
"$d/helper" stats | awk 'NF!=8 || $7<=0 || $8<=0 {exit 1}'
echo 'backend tests OK'
SIZE=0 check 0 preview upgrade app
grep -q 'Дополнительно по APK: 0 КиБ' <<END
$out
END
check 1 preview no-backup upgrade app
check 0 settings backup off
check 0 settings 4 development
grep -qx '4 development off' "$d/prefs"
check 1 preview upgrade app
check 0 preview no-backup upgrade app
BAD=1 check 0 apply no-backup upgrade app
check 0 settings backup on
grep -qx '4 development' "$d/prefs"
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
 */batchpkg-*.sh.sig) [ -f "$d/mock.sig" ] && cp "$d/mock.sig" "$5" || exit 1 ;;
 */batchpkg-*.sh) cp "$d/future" "$5" ;;
 *) exit 1 ;;
esac
MOCK
chmod +x "$d/wget"
echo 'echo updated > "$d/done"' > "$d/future"
export HASH=$(sha256sum "$d/future" | cut -d' ' -f1) LATEST=1.1.1
check 0 check
echo "$out" | grep -q '^1.1.1 .* stable https$'
check 1 selfupdate 1.1.1 "$HASH" development https
check 1 selfupdate 1.1.1 "$HASH" stable usign
check 1 selfupdate 1.1.1 incorrect stable https
LATEST=0.3.1 check 1 selfupdate 0.3.1 "$HASH" stable https
echo '#' >> "$d/future"
check 1 selfupdate 1.1.1 "$HASH" stable https
test ! -f "$d/done"
sed -i '$d' "$d/future"
check 0 selfupdate 1.1.1 "$HASH" stable https
grep -q updated "$d/done"
rm "$d/done"
echo test > "$d/release.pub"
cat > "$d/usign" <<'MOCK'
#!/bin/sh
[ "$1" = -V ] && [ "$3" = "$d/release.pub" ] && [ "$(cat "$7")" = verified ]
MOCK
chmod +x "$d/usign"
check 0 check
echo "$out" | grep -q '^1.1.1 .* stable usign$'
check 1 selfupdate 1.1.1 "$HASH" stable https
check 1 selfupdate 1.1.1 "$HASH" stable usign
echo invalid > "$d/mock.sig"
check 1 selfupdate 1.1.1 "$HASH" stable usign
test ! -f "$d/done"
echo verified > "$d/mock.sig"
check 0 selfupdate 1.1.1 "$HASH" stable usign
grep -q updated "$d/done"
echo 'update tests OK'
check 2 suggest extra0 '../bad'
check 0 suggest extra0 extra1
"$d/helper" updates
"$d/helper" versions
grep -q -- '--upgradable --available active$' "$d/queries"
grep -q -- '--from repositories --available active$' "$d/queries"
check 0 suggest active
test "$("$d/helper" updates)" = '[]'
check 0 unhold active
mkdir "$d/cron"
cat > "$d/crontab" <<'MOCK'
#!/bin/sh
[ "$1" = -c ] && [ "$2" = "$d/cron" ] && cp "$3" "$d/cron/root"
MOCK
cat > "$d/cron-service" <<'MOCK'
#!/bin/sh
case "$1" in enabled) exit 0;; start) touch "$d/started";; *) exit 1;; esac
MOCK
echo '#!/bin/sh
[ "$1" != crond ] || [ -f "$d/started" ]' > "$d/pidof"
chmod +x "$d/crontab" "$d/cron-service" "$d/pidof"
check 2 schedule weekly 24
check 2 schedule 'daily;bad' 0
check 0 schedule daily 3
test -f "$d/started"
echo '1 2 * * * /other' >> "$d/cron/root"
check 0 schedule weekly 7
grep -Fqx '0 7 * * 0 /usr/libexec/batchpkg scheduled # batchpkg' "$d/cron/root"
test "$(wc -l < "$d/cron/root")" = 2
"$d/helper" policy > "$d/policy"
grep -q '^weekly 7 0 65536' "$d/policy"
# A scan must never apply packages or replace the backup job.
check 2 autoscan '*/1' 3
check 2 schedule 6 3
check 0 autoscan 6 0
grep -Fqx '17 */6 * * * /usr/libexec/batchpkg monitor # batchpkg-monitor' "$d/cron/root"
"$d/helper" monitoring | grep -q '^6 0 no '
check 0 autoscan 12 0
check 0 autoscan weekly 9
check 0 autoscan daily 8
grep -Fqx '17 8 * * * /usr/libexec/batchpkg monitor # batchpkg-monitor' "$d/cron/root"
grep -Fqx '0 7 * * 0 /usr/libexec/batchpkg scheduled # batchpkg' "$d/cron/root"
test "$(wc -l < "$d/cron/root")" = 3
check 0 autoscan off 3
test "$(wc -l < "$d/cron/root")" = 2
cp "$d/changed" "$d/before"
cp "$d/jsonfilter" "$d/orig-jsonfilter"
cat > "$d/jsonfilter" <<'MOCK'
#!/bin/sh
if [ "$1" = -e ] && [ "$2" = '@.ok' ]; then
 grep -q '"ok":true' && echo true; exit
fi
case "$2" in
 */scan-*/data)
 case "$4" in
  *.name) printf 'active\nactive\n' ;;
  *.version) printf '1\n%s\n' "${CANDIDATE:-2}" ;;
 esac ;;
 *) exec "$d/orig-jsonfilter" "$@" ;;
esac
MOCK
cat > "$d/curl" <<'MOCK'
#!/bin/sh
echo "$*" >>"$d/curlargs"
grep -Eq '^url = "https://api.telegram.org/bot[0-9]+:[A-Za-z0-9_-]+/sendMessage"$' || exit 1
echo sent >>"$d/count"
if [ "${FAILBOT:-0}" = 1 ]; then echo '{"ok":false}'; else echo '{"ok":true}'; fi
MOCK
chmod +x "$d/curl" "$d/jsonfilter"
export SCANNING=1
check 0 monitor now
test ! -e "$d/count"
grep -q -- '--upgradable --available extra0 active$\|--upgradable --available active$' "$d/queries"
printf 'bad\n-123\n' > "$d/state/telegram.input"
check 1 botstore
test ! -e "$d/state/telegram.input"
printf '123:abcdefghijklmnopqrstuvwxyz\n-123\n' > "$d/state/telegram.input"
check 0 botstore
test "$(stat -c %a "$d/telegram")" = 600
check 0 bottest
check 0 monitor now
"$d/helper" monitor >/dev/null
test "$(wc -l < "$d/count")" = 2
FAILBOT=1 CANDIDATE=3 check 1 monitor now
CANDIDATE=3 check 0 monitor now
CANDIDATE=3 check 0 monitor now
test "$(wc -l < "$d/count")" = 4
SCANFAIL=1 check 1 monitor now
test "$(wc -l < "$d/count")" = 4
SCANNING=0 check 0 monitor now
test ! -f "$d/state/sent"
check 0 monitor now
test "$(wc -l < "$d/count")" = 5
grep -q 'Доступно обновлений: 1' "$d/curlargs"
"$d/helper" monitoring > "$d/public"
if grep -q 'abcdefghijklmnopqrstuvwxyz' "$d/curlargs" "$d/public" "$d/state/history"; then exit 1; fi
check 0 botclear
test ! -e "$d/telegram"
check 1 bottest
cmp "$d/before" "$d/changed"
mv "$d/orig-jsonfilter" "$d/jsonfilter"
unset SCANNING
echo 'scheduled checks and Telegram mocks OK'
check 0 schedule off 3
test "$(cat "$d/cron/root")" = '1 2 * * * /other'
check 2 retention 7
check 2 destination '/tmp/test'
# Simulate a mount record, substituting the test account and a temporary path.
mkdir "$d/Disk One"
mntid=$(cd "$d/Disk One" && exec 8<. && awk '$1=="mnt_id:"{print $2}' /proc/self/fdinfo/8)
printf '%s 1 1:1 / %s/Disk\\040One rw,relatime - ext4 /dev/sda1 rw\n' "$mntid" "$d" > "$d/mounts"
sed -i -e 's@\$5 ~ /.* \&\& \$6 ~@\$6 ~@' -e "s/+0\[\[:space:\]\]/+$(id -u)[[:space:]]/" "$d/helper"
key=$("$d/helper" storage | awk 'NR==2{print $1}')
test "${#key}" = 64
check 0 destination "$key"
"$d/helper" policy | awk 'END{exit NR!=1}'
# Exercise the entire external drive suite without stat in the helper PATH.
mkdir "$d/minimal"
for util in awk cat chmod cmp cp cut date dirname flock grep gunzip gzip head id ls mkdir mktemp mv readlink rm rmdir sed sha256sum sort tail tar tr uname wc xargs; do
 ln -s "$(command -v "$util")" "$d/minimal/$util"
done
cp "$d/helper" "$d/full-helper"
printf '#!/bin/sh\nPATH="$d:$d/minimal" exec "$d/full-helper" "$@"\n' > "$d/helper"
check 0 snapshot
check 0 snapshot
test "$(find "$d/Disk One" -name '*.tar.gz' | wc -l)" = 2
"$d/helper" download | tar -tzf - | grep -q helper
check 0 preview upgrade app
check 0 apply upgrade app
test "$(find "$d/Disk One" -name '*.tar.gz' | wc -l)" = 3
dir=$(find "$d/Disk One" -name 'batchpkg-*' -type d)
current=$(cat "$dir/.latest")
"$d/helper" policy | awk -v f="$current" -v n="$(wc -c < "$dir/$current")" 'NR>1 && NF==8 && $1==f && $5==n {ok=1} END{exit !ok}'
printf '#!/bin/sh\nexit 1\n' > "$d/date"
chmod +x "$d/date"
"$d/helper" policy | awk 'NR>1 && NF==8 && $5>0 && length($6)==64 {n++} END{exit n!=3}'
printf '#!/bin/sh\nexit 1\n' > "$d/wc"
chmod +x "$d/wc"
if "$d/helper" policy; then exit 1; fi
rm "$d/date" "$d/wc"
echo 'Archive inventory without stat or date -r OK'
check 0 verify "$current"
check 0 manifest "$current"
echo "$out" | grep -q '^---FILES---'
check 1 verify '../helper'
check 1 manifest 'config.tar.gz'
ln -s "$d/helper" "$dir/config-19990101-121212-abcdef.tar.gz"
check 1 verify config-19990101-121212-abcdef.tar.gz
rm "$dir/config-19990101-121212-abcdef.tar.gz"
"$d/helper" archive "$current" | cmp - "$dir/$current"
cp "$dir/$current" "$dir/config-19990101-121212-abcdef.tar.gz"
check 0 verify config-19990101-121212-abcdef.tar.gz
echo corrupted >> "$dir/$current.json"
check 1 verify "$current"
check 1 manifest "$current"
check 2 retention 1
check 0 retention 10
check 0 autoscan daily 4
"$d/helper" policy > "$d/policy"
grep -q "^off 3 10 " "$d/policy"
check 0 retention 3
BAD=1 check 1 snapshot
test "$(find "$dir" -name '*.tar.gz' | wc -l)" = 4
"$d/helper" scheduled >/dev/null
test "$(find "$dir" -name '*.tar.gz' | wc -l)" = 4
test "$(find "$dir" -name '*.json' | wc -l)" = 3
test -f "$dir/config-19990101-121212-abcdef.tar.gz"
check 0 verify "$(cat "$dir/.latest")"
grep -q 'scheduled код=0' "$d/state/history"
revision() { "$d/helper" policy | awk 'NR==1 {print $5}'; }
legacy=config-19990101-121212-abcdef.tar.gz
latest=$(cat "$dir/.latest")
check 0 retention 10
for n in 01 02 03 04 05 06 07 08 09 10; do
 name=config-20000101-0000$n-abc123.tar.gz
 cp "$dir/$latest" "$dir/$name"
 if [ "$n" -le 7 ]; then
   cp "$dir/$latest.json" "$dir/$name.json"
   cp "$dir/$latest.sha256" "$dir/$name.sha256"
 fi
done
"$d/helper" policy | awk 'NR>1 {count++; old+=($2=="legacy"); over+=$8} END{exit !(count==14 && old==4 && !over)}'
rev=$(revision)
check 1 manage delete "$rev" "$legacy" "$latest"
check 1 manage delete "$rev" ../helper
check 1 manage trim "$rev" "$legacy"
test -f "$dir/$legacy"
first=config-20000101-000001-abc123.tar.gz
check 0 manage pin "$rev" "$first"
check 1 manage delete "$rev" "$legacy"
check 1 manage delete "$(revision)" "$first"
check 0 retention 3
over=$("$d/helper" policy | awk '$8==1 {print $1}')
test "$(echo "$over" | wc -l)" = 6
check 0 manage trim "$(revision)" $over
for name in $over; do
 for suffix in '' .sha256 .json; do test ! -e "$dir/$name$suffix"; done
done
check 0 snapshot
test -f "$dir/$first.pin" && test -f "$dir/$first"
check 0 manage unpin "$(revision)" "$first"
check 0 manage delete "$(revision)" "$first" "$legacy" config-20000101-000008-abc123.tar.gz config-20000101-000009-abc123.tar.gz config-20000101-000010-abc123.tar.gz
test ! -e "$dir/$first.pin"
check 0 verify "$(cat "$dir/.latest")"
echo 'Archive protections, preview and retention OK'
check 0 preview upgrade app
cp "$d/state/config.tar.gz" "$d/old"
: >"$d/mounts"
check 1 snapshot
check 1 apply upgrade app
cmp "$d/old" "$d/state/config.tar.gz"
test "$(find "$d/Disk One" -name '*.tar.gz' | wc -l)" = 3
check 0 destination ram
check 0 snapshot
echo '0.4.1 storage and exclusions OK'
for invalid in '--help' 'local.apk' 'a/b'; do
 if sh "$d/helper" localmeta "$invalid"; then exit 1; else test "$?" = 2; fi
done
