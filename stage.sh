#!/usr/bin/env bash
set -euo pipefail
source /etc/os-release
mkdir reports samples
kind=nts
[[ "$BUILD" = release ]] || kind=nts-dbgsym
suffix=
[[ "$(uname -m)" != aarch64 ]] || suffix=_arm64
name="php_8.4-$kind+ubuntu$VERSION_ID$suffix.tar.zst"
key="$IMAGE-$BUILD"
base="samples/stock-$key.tar.zst"
curl -fsSL --connect-timeout 15 --retry 2 -o "$name" "https://github.com/shivammathur/php-ubuntu/releases/download/builds/$name"
grep -F "  $name" archives.sha256 | sha256sum -c -
mv "$name" "$base"
zstd -qdc "$base" > input.tar
sha256sum input.tar > "reports/$key.raw"
pzstd --version
zstd --version
for level in 19 20; do
  file="samples/p$level-$key.tar.zst"
  /usr/bin/time -f '%e' -o "reports/$key.$level.time" pzstd --ultra -p 4 "-$level" -q -c <input.tar >"$file"
  pzstd -p 4 -qdc "$file" | cmp input.tar -
  zstd -qdc "$file" | cmp input.tar -
done
for file in samples/*.tar.zst; do
  zstd -lv "$file" >>"reports/$key.info" 2>&1
  tar -I zstd -tf "$file" > entries
  if [ -f original.entries ]; then cmp original.entries entries; else cp entries original.entries; fi
done
cat "reports/$key.info"
(cd samples && sha256sum -- *.tar.zst) | tee "reports/$key.sha256"
