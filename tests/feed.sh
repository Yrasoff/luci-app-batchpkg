#!/bin/bash
# Local, offline OPKG repository with a dependency and two version changes.
set -euo pipefail
out=$1
mkdir -p "$out"
out=$(realpath "$out")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
mkdir control data
echo 2.0 > debian-binary
for spec in bp-lib:1 bp-a:1 bp-b:1 bp-a:2 bp-b:2; do
 name=${spec%:*}
 version=${spec#*:}
 file=${name}_${version}_all.ipk
 echo "$version" > "data/$name"
 {
  echo "Package: $name"
  echo "Version: $version"
  echo 'Architecture: all'
  echo 'Installed-Size: 1024'
  if [ "$name" = bp-a ]; then echo 'Depends: bp-lib'; fi
  echo 'Description: Batchpkg test'
 } >control/control
 tar -czf control.tar.gz -C control .
 tar -czf data.tar.gz -C data .
 tar -czf "$out/$file" ./debian-binary ./control.tar.gz ./data.tar.gz
 rm "data/$name"
 {
  cat control/control
  echo "Filename: $file"
  echo "Size: $(wc -c < "$out/$file")"
  echo "SHA256sum: $(sha256sum "$out/$file" | cut -d' ' -f1)"
  echo
 } >> "$out/list$version"
done
