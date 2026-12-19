#!/bin/sh
set -eu
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
export d PATH="$d:$PATH"
cmd=$(grep '^(f=$(mktemp ' README.md)
read -r version digest <channels/stable.txt
export installer="batchpkg-$version.sh"
cat > "$d/wget" <<'MOCK'
#!/bin/sh
set -eu
[ "$1" = -O ]
[ "$3" = "https://raw.githubusercontent.com/Yrasoff/luci-app-batchpkg/main/$installer" ]
echo "$2" > "$d/path"
case "$mode" in
 fail) exit 1 ;;
 bad) echo 'invalid file' > "$2" ;;
 ok) cp "$installer" "$2" ;;
esac
MOCK
cat > "$d/sh" <<'MOCK'
#!/bin/sh
cmp "$1" "$installer" && touch "$d/ran"
MOCK
chmod +x "$d/sh" "$d/wget"
for mode in bad fail; do
 if mode=$mode /bin/sh -c "$cmd"; then exit 1; fi
 test ! -f "$d/ran"
 test ! -e "$(cat "$d/path")"
done
mode=ok /bin/sh -c "$cmd"
test -f "$d/ran"
test ! -e "$(cat "$d/path")"
echo 'wget installation command OK'
