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
 if "$h" apply upgrade busybox; then exit 1; fi
'
