#!/bin/bash
# Test the production helper with real BusyBox and OPKG on a disposable x86_64 rootfs.
set -euo pipefail
tmp=$(mktemp -d)
trap 'sudo rm -rf "$tmp"' EXIT
curl -fsSL --retry 3 https://downloads.openwrt.org/releases/24.10.4/targets/x86/64/openwrt-24.10.4-x86-64-rootfs.tar.gz -o "$tmp/root.tar.gz"
echo "e7f8ab84eef55c7eb23492de7b0517dbc23fbedaa4abbb680fe64720c309dc03  $tmp/root.tar.gz" | sha256sum -c -
root="$tmp/root"
mkdir "$root"
sudo tar -xzf "$tmp/root.tar.gz" -C "$root"
sudo mkdir -p "$root/dev" "$root/tmp" "$root/usr/libexec"
sudo touch "$root/dev/null"
sudo install -m755 root/usr/libexec/batchpkg "$root/usr/libexec/"
sudo chroot "$root" /bin/sh -ec '
 export PATH=/usr/sbin:/usr/bin:/sbin:/bin
 mkdir -p /var/lock /var/opkg-lists
 h=/usr/libexec/batchpkg
 "$h" info | grep "opkg.*24.10.4"
 "$h" installed | grep "^busybox - "
 "$h" localmeta busybox | grep "^Package: busybox"
 "$h" updates >/tmp/updates
 "$h" catalog >/tmp/catalog
'
bash tests/feed.sh "$tmp/feed"
sudo cp -r "$tmp/feed" "$root/tmp/"
head -c 8192 /dev/urandom | sudo tee "$root/dev/urandom" >/dev/null
sudo chroot "$root" /bin/sh -ec '
 export PATH=/usr/sbin:/usr/bin:/sbin:/bin
 echo "src/gz bp file:///tmp/feed" >/etc/opkg/distfeeds.conf
 echo > /etc/opkg/customfeeds.conf
 cat /etc/opkg.conf
 usign -G -p /tmp/pub -s /tmp/sec -c fixture
 cp /tmp/pub /etc/opkg/keys/$(usign -F -p /tmp/pub)
 usign -S -m /tmp/feed/list1 -s /tmp/sec -x /var/opkg-lists/bp.sig
 gzip -c /tmp/feed/list1 >/var/opkg-lists/bp
 opkg list | grep bp-
 opkg info bp-a
 # The unpacked filesystem has no mounted overlay or running sysupgrade services.
 mkdir -p /tmp/test-bin
 export PATH=/tmp/test-bin:$PATH
 printf "#!/bin/sh\\necho disk 65536 0 65536 0%% /\\n" >/tmp/test-bin/df
 printf "#!/bin/sh\\ntar -czf - /etc/opkg.conf\\n" >/tmp/test-bin/sysupgrade
 if ! command -v flock; then printf "#!/bin/sh\\nexit 0\\n" >/tmp/test-bin/flock; fi
 chmod +x /tmp/test-bin/*
 h=/usr/libexec/batchpkg
 run(){
   result=$("$h" "$@")
   echo "$result"
   echo "$result" | grep -qx "BATCHPKG_STATUS=0"
 }
 commit(){
   before=$(sha256sum /usr/lib/opkg/status)
   run preview "$@"
   test "$before" = "$(sha256sum /usr/lib/opkg/status)"
   token=$(echo "$result" | awk "NR==1 {print \$2}")
   run apply "$token" "$@"
 }
 commit add bp-a bp-b
 test -s /tmp/luci-batchpkg/opkg-backup.tar.gz
 test "$(cat /bp-lib)" = 1
 cat /tmp/feed/list1 /tmp/feed/list2 >/tmp/joined
 usign -S -m /tmp/joined -s /tmp/sec -x /var/opkg-lists/bp.sig
 gzip -c /tmp/joined >/var/opkg-lists/bp
 opkg list-upgradable
 run settings backup off
 mv /tmp/test-bin/sysupgrade /tmp/saved-backup-command
 printf "#!/bin/sh\\nexit 1\\n" >/tmp/test-bin/sysupgrade
 chmod +x /tmp/test-bin/sysupgrade
 commit no-backup upgrade bp-a bp-b
 mv /tmp/saved-backup-command /tmp/test-bin/sysupgrade
 run settings backup on
 test "$(cat /bp-a)" = 2
 test "$(cat /bp-b)" = 2
 commit fix bp-b
 test "$(cat /bp-b)" = 2
 commit del bp-b
 test ! -f /bp-b
 echo "OPKG offline transaction tests OK"
'
