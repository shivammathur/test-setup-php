#!/usr/bin/env bash
set -euo pipefail
source <(sed -n '/^check_php_manifest() {/,/^}/p' candidate.sh)
source <(sed -n '/^declare -A php_versions=(/,/^)/p' candidate.sh)
manifest=/tmp/test-manifest
PHP_PKG_SUFFIX=''
build=nts
php() { "/usr/bin/php$version" "$@"; }
expect() {
  if check_php_manifest; then actual=hit; else actual=miss; fi
  printf '%s %s %s %s\n' "$version" "$php_release" "$PHP_PKG_SUFFIX" "$actual"
  [[ $actual = "$1" ]]
}
for version in 8.2 8.3 8.4 8.5 8.6; do
  php_release=${php_versions[$version]}
  installed=$("/usr/bin/php$version" -n -r 'echo PHP_VERSION;')
  if [[ $installed = "$php_release" ]]; then expect hit; else expect miss; fi
done
version=8.4
php_release=8.4.29
expect hit
for PHP_PKG_SUFFIX in -zts -asan -zts-asan -dbgsym -zts-dbgsym; do expect miss; done
PHP_PKG_SUFFIX=''
build=zts
expect miss
build=nts
for php_release in '8.4.29-1' '8.4.28' '8.4.30' '8.4.29-dev abc' '' ; do expect miss; done
php_release=8.4.29
: > "$manifest"
expect miss
echo "8.4.29 wrong" > "$manifest"
expect miss
sha=$(sha256sum /usr/bin/php8.4)
echo "8.4.29 ${sha%% *}" > "$manifest"
expect hit
PHP_PKG_SUFFIX=-zts
expect miss
