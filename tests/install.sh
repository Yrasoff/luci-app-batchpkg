#!/bin/sh
set -eu
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
mkdir -p "$d/www/luci-static/resources" "$d/etc/init.d" "$d/bin"
for c in apk sysupgrade jsonfilter; do printf '#!/bin/sh\nexit 0\n' >"$d/bin/$c"; done
cp "$d/bin/apk" "$d/etc/init.d/rpcd"
chmod +x "$d"/bin/* "$d/etc/init.d/rpcd"
export PATH="$d/bin:$PATH"
sed -e '3d' -e "s@/usr/libexec/batchpkg ]; then /usr/libexec/batchpkg schedule@/usr/libexec/batchpkg ]; then $d/usr/libexec/batchpkg schedule@" -e "s@^ if \[ -x /usr/libexec/batchpkg@ if [ -x $d/usr/libexec/batchpkg@" -e "/^ mv -f \//s@ /@ $d/@g" -e '/^ \[ -x \/usr\/bin\/apk/d' -e "/^ \(ln -sf batchpkg.js \|test -s \|mkdir -p \|rm -f \|chmod [0-9]* \|cat >\)\//s@/@$d/@" -e "s@^/etc/init.d@$d/etc/init.d@" -e 's@^rm -f /tmp/luci-indexcache.*@true@' batchpkg-0.7.0.sh > "$d/test"
sh "$d/test"
sh "$d/test"
diff -r root/usr "$d/usr"
cmp htdocs/luci-static/resources/view/batchpkg.js "$d/www/luci-static/resources/view/batchpkg_v0_7_0.js"
cmp htdocs/luci-static/resources/view/batchpkg.js "$d/www/luci-static/resources/view/batchpkg.js"
sed -i -e "s|^state=.*|state=$d/state|" -e "s|^cron_dir=.*|cron_dir=$d/cron|" "$d/usr/libexec/batchpkg"
sh "$d/test" remove
test -z "$(find "$d/usr" "$d/www" ! -type d)"
