#!/usr/bin/env bash
set -euo pipefail
curl -fsSL --retry 3 "https://github.com/shivammathur/php-builder/releases/download/$SERIES/install.sh" -o installer.sh
sha256sum installer.sh
version=$SERIES
build=$BUILD
PHP_PKG_SUFFIX=-asan
if [[ $build == zts ]]; then PHP_PKG_SUFFIX=-zts-asan; fi
manifest="/etc/php/$version/.php-builder-manifest"
archive="php_$version$PHP_PKG_SUFFIX+ubuntu24.04.tar.zst"
curl -fsSL --retry 3 "https://github.com/shivammathur/php-builder/releases/download/$version/$archive" -o "/tmp/$archive"
# Install the package in this disposable runner without changing the downloaded archive.
sudo tar -I zstd -xf "/tmp/$archive" -C / --no-same-owner
mkdir -p /tmp/selected
ln -s "/usr/bin/php$version" /tmp/selected/php
ln -s "/usr/bin/php-config$version" /tmp/selected/php-config
export PATH=/tmp/selected:$PATH
php -n -r 'printf("PHP %s ZTS=%d DEBUG=%d %s\n",PHP_VERSION, PHP_ZTS, PHP_DEBUG, PHP_EXTENSION_DIR);'
grep -E '^(version|extension_dir)=' "/usr/bin/php-config$version"
test -s "$manifest"
cat "$manifest"
source <(sed -n '/^declare -A php_versions=(/,/^)/p' installer.sh)
source <(sed -n '/^check_php_manifest() {/,/^}/p' installer.sh)
php_release=${php_versions[$version$PHP_PKG_SUFFIX+ubuntu24.04]:-${php_versions[$version]}}
check_php_manifest
sudo mv "$manifest" /tmp/saved-manifest
if check_php_manifest; then
  echo "Matched $php_release $PHP_PKG_SUFFIX with no manifest"
else
  echo "Missed $php_release $PHP_PKG_SUFFIX with no manifest"
  exit 1
fi
for bad in '' -zts -asan -zts-asan; do
  if [[ $bad != "$PHP_PKG_SUFFIX" ]] && (PHP_PKG_SUFFIX=$bad; check_php_manifest); then exit 1; fi
done
if (php_release="$php_release-1"; check_php_manifest); then exit 1; fi
if (php_release="8.7.0-dev 123"; check_php_manifest); then exit 1; fi
echo 'Mismatched variants, numbered builds and nightlies rejected'
