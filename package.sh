#!/usr/bin/env bash
set -euo pipefail
# Repackage the selected release payload, which is already stripped and staged.
# shellcheck source=/dev/null
source candidate/package.sh
# shellcheck source=/dev/null
source /etc/os-release
export PHP_VERSION="$SERIES" PHP_PKG_SUFFIX='' ASAN='' INSTALL_ROOT=/tmp/payload
if [[ $BUILD = zts ]]; then PHP_PKG_SUFFIX=-zts; fi
if [[ $FLAVOR = asan ]]; then PHP_PKG_SUFFIX+=-asan; ASAN=asan; fi
suffix=$PHP_PKG_SUFFIX
if [[ $FLAVOR = debug ]]; then suffix+=-dbgsym; fi
platform="$ID$VERSION_ID"
if [[ $(arch) = aarch64 ]]; then platform+=_arm64; fi
target="$SERIES$suffix+$platform"
file=php_$target.tar.zst
mkdir -p "$INSTALL_ROOT" /tmp/repacked
curl --retry 4 --retry-all-errors -fsSL "https://github.com/shivammathur/php-builder/releases/download/$SERIES/$file" -o /tmp/source.tar.zst
command tar -I zstd -xf /tmp/source.tar.zst -C "$INSTALL_ROOT" --no-same-owner
strip_debug() { :; }
copy_debug_symbols() { :; }
stage_library_overlays() { :; }
# Keep the archive contents and use fast compression for the selected test package.
tar() {
  if [[ ${4##*/} = "$file" ]]; then
    chmod +x "$INSTALL_ROOT/usr/bin/php-config$SERIES"
    command tar -I 'zstd -1 -T2' -cf "/tmp/repacked/$file" "${@:5}"
  fi
}
# Prove the packaging step can read the version without executing php-config.
chmod -x "$INSTALL_ROOT/usr/bin/php-config$SERIES"
package_php
command tar -I zstd -xOf "/tmp/repacked/$file" "./etc/php/$SERIES/.php-builder-manifest" > /tmp/packaged.manifest
cat /tmp/packaged.manifest
if grep -Eq 'ubuntu|debian|arm64' /tmp/packaged.manifest; then exit 1; fi
echo "Repackaged $file with embedded manifest"
