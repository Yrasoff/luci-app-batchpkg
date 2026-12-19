#!/bin/sh
set -eu
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
mkdir -p "$d/www/luci-static/resources" "$d/etc/init.d" "$d/bin"
for c in apk sysupgrade jsonfilter; do printf '#!/bin/sh\nexit 0\n' >"$d/bin/$c"; done
cp "$d/bin/apk" "$d/etc/init.d/rpcd"
chmod +x "$d"/bin/* "$d/etc/init.d/rpcd"
export PATH="$d/bin:$PATH"
sed -e '3d' -e "/^ mv -f \//s@ /@ $d/@g" -e '/^ \[ -x \/usr\/bin\/apk/d' -e "/^ \(mkdir -p \|rm -f \|chmod [0-9]* \|cat >\)\//s@/@$d/@" -e "s@^/etc/init.d@$d/etc/init.d@" -e 's@^rm -f /tmp/luci-indexcache.*@true@' batchpkg-0.4.1.sh > "$d/test"
sh "$d/test"
sh "$d/test"
diff -r root/usr "$d/usr"
diff -r htdocs "$d/www"
sh "$d/test" remove
test -z "$(find "$d/usr" "$d/www" -type f)"
