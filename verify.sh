#!/usr/bin/env bash
set -e
echo "CACHE ${HIT:-false}"
cat /tmp/setup-timing.log
if [[ -f /tmp/preinstalled.sha256 ]]; then
  if sha256sum -c /tmp/preinstalled.sha256; then echo 'BINARY preserved'; else echo 'BINARY changed'; fi
else
  echo 'BINARY new'
fi
if [[ -f /etc/php/$PHP_VERSION/.php-builder-manifest ]]; then
  echo "MANIFEST $(cat "/etc/php/$PHP_VERSION/.php-builder-manifest")"
fi
if [[ -f /tmp/install.sh ]]; then sha256sum /tmp/install.sh; fi
if [[ $STAGE == warm ]]; then test "$HIT" = true; fi
# shellcheck disable=SC2016
php -r '
echo PHP_VERSION, PHP_EOL;
if (PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION !== getenv("PHP_VERSION")) exit(1);
foreach (["xml","gd","imagick","curl","mysqli","pdo_mysql","bcmath","mbstring"] as $mod) {
  if (!extension_loaded($mod)) { echo "Missing ", $mod, PHP_EOL; exit(1); }
}
if (extension_loaded("xdebug") || extension_loaded("pcov")) exit(1);'
composer --version
if [[ ${TEST:-} = 2.41.0-candidate || ${TEST:-} = 2.41.0-repeat ]]; then
  cmp /tmp/install.sh candidate.sh
  grep -q ' check_manifest$' /tmp/setup-timing.log
  if sed -n '/ check_manifest$/,$p' /tmp/setup-timing.log | grep -Eq ' (extract|install_packages|apt_install|update_lists)$'; then exit 1; fi
  test ! -e /etc/php/8.4/.php-builder-manifest
  sha256sum -c /tmp/preinstalled.sha256
elif [[ ${TEST:-} = 2.41.0-current ]]; then
  grep -q ' extract$' /tmp/setup-timing.log
  test -s /etc/php/8.4/.php-builder-manifest
fi
