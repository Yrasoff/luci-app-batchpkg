#!/bin/sh
set -eu
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
mkdir -p "$d/www/luci-static/resources" "$d/etc/init.d" "$d/bin"
for c in apk sysupgrade jsonfilter; do printf '#!/bin/sh\nexit 0\n' >"$d/bin/$c"; done
printf '#!/bin/sh\n[ "$1" != info ]\n' > "$d/bin/apk"
cp "$d/bin/apk" "$d/etc/init.d/rpcd"
chmod +x "$d"/bin/* "$d/etc/init.d/rpcd"
export PATH="$d/bin:$PATH"
sed -e '3d' -e 's@^\. /etc/openwrt_release@DISTRIB_RELEASE=25.12.6@'  -e "s@/tmp/luci-batchpkg/pending@$d/tmp/luci-batchpkg/pending@" -e "/^ printf /s@>/usr/@>$d/usr/@" -e "/^ if \[ -x \/usr\/libexec\/batchpkg/,/^ fi/s@/usr/libexec/batchpkg@$d/usr/libexec/batchpkg@g" -e "/^ mv -f \//s@ /@ $d/@g" -e '/^ \[ -x \/usr\/bin\/apk/d' -e "/^ \(ln -sf batchpkg.js \|test -s \|mkdir -p \|rm -f \|chmod [0-9]* \|cat >\)\//s@/@$d/@" -e "s@^/etc/init.d@$d/etc/init.d@" -e 's@^rm -f /tmp/luci-indexcache.*@true@' versions/batchpkg-1.0.103.sh > "$d/test"
sh "$d/test"
sh "$d/test"
sh tools/menu.sh | cmp - "$d/usr/lib/lua/luci/i18n/batchpkg.ru.lmo"
diff -r -x lib root/usr "$d/usr"
cmp htdocs/luci-static/resources/view/batchpkg.js "$d/www/luci-static/resources/view/batchpkg_v1_0_103.js"
cmp htdocs/luci-static/resources/view/batchpkg.js "$d/www/luci-static/resources/view/batchpkg.js"
sed -i -e "s|^telegram=.*|telegram=$d/telegram|" -e "s|^state=.*|state=$d/state|" -e "s|^cron_dir=.*|cron_dir=$d/cron|" "$d/usr/libexec/batchpkg"
sh "$d/test" remove
test -z "$(find "$d/usr" "$d/www" ! -type d)"
mkdir -p "$d/tmp/luci-batchpkg"
echo guard.test > "$d/tmp/luci-batchpkg/pending"
if sh "$d/test"; then exit 1; fi
rm "$d/tmp/luci-batchpkg/pending"
printf '#!/bin/sh\nexit 0\n' > "$d/bin/apk"
if sh "$d/test"; then exit 1; fi
test ! -e "$d/usr/libexec/batchpkg"
