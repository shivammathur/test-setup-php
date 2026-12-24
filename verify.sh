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
if [[ ${TEST:-} == 2.41.0-live ]]; then
  echo "9138884ed81d289302cce41992292201c52693056ee9361f1331048d10c35fdf  /tmp/install.sh" | sha256sum -c -
  grep -q ' check_manifest$' /tmp/setup-timing.log
  if grep -q ' extract$' /tmp/setup-timing.log; then exit 1; fi
  test ! -e /etc/php/8.4/.php-builder-manifest
  sha256sum -c /tmp/preinstalled.sha256
fi
