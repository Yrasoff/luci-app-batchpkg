#!/bin/bash
set -euo pipefail
repo=$(pwd)
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cd "$dir"
format=${1:-apk}
case "$format" in
 apk)
  target=25.12.6/targets/rockchip/armv8
  archive=openwrt-sdk-25.12.6-rockchip-armv8_gcc-14.3.0_musl.Linux-x86_64.tar.zst
  digest=2a45cbfa7e6cce588d006039205afba03bd242e90d2df4dc442920716a642ce0 ;;
 ipk)
  target=24.10.4/targets/ramips/mt7621
  archive=openwrt-sdk-24.10.4-ramips-mt7621_gcc-13.3.0_musl.Linux-x86_64.tar.zst
  digest=e857be9826272de900094246d2cea51c409ebc3b8da428471a4333814112a498 ;;
 *) exit 2 ;;
esac
curl -fLsS --retry 3 "https://downloads.openwrt.org/releases/$target/$archive" -o sdk.tar.zst
echo "$digest  sdk.tar.zst" | sha256sum -c -
tar --zstd -xf sdk.tar.zst --strip-components=1
mkdir -p package/luci-app-batchpkg
cp -a "$repo"/{Makefile,htdocs,root,tools} package/luci-app-batchpkg/
./scripts/feeds update base luci
./scripts/feeds install -p luci luci-base
./scripts/feeds install -p base flock
printf '%s\n' 'CONFIG_PACKAGE_luci-app-batchpkg=m' '# CONFIG_ALL is not set' '# CONFIG_ALL_NONSHARED is not set' '# CONFIG_ALL_KMODS is not set' > .config
make defconfig
grep '^CONFIG_PACKAGE_luci-app-batchpkg=[ym]' .config
make -j2 package/luci-app-batchpkg/compile V=s
mapfile -t apks < <(find bin/packages -type f -name "luci-app-batchpkg[-_]*.$format")
test "${#apks[@]}" -eq 1
mkdir -p "$repo/dist"
cp "${apks[0]}" "$repo/dist/"
