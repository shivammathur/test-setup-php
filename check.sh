#!/usr/bin/env bash
set -euo pipefail
grep -q $'php-builder\ttotal\t.*\t0$' "$PHP_BUILDER_TIMINGS"
php -v
php -r 'exit((PHP_MAJOR_VERSION===8 && PHP_MINOR_VERSION===5 && (bool) PHP_ZTS === (getenv("TEST_MODE")==="zts")) ? 0 : 1);'
test "$(php -r 'echo PHP_VERSION;')" = "$(php-config --version)"
php -m > /tmp/mods 2>/tmp/startup
cat /tmp/mods /tmp/startup
! grep -Eqi 'warning|error|unable to load' /tmp/mods /tmp/startup || exit 1
phpize -v
php-cgi -v
phpdbg -V
sudo --preserve-env=ASAN_OPTIONS,UBSAN_OPTIONS,ZEND_DONT_UNLOAD_MODULES,USE_ZEND_ALLOC php-fpm -t
pecl -V
if [[ -d /run/systemd/system ]]; then systemctl is-active "php$PHP_VERSION-fpm"; fi
if [[ $TEST_MODE == asan ]]; then [[ $(php-config --extension-dir) = *-asan ]]; fi
if [[ $TEST_MODE == debug ]]; then test -d /usr/lib/debug/.build-id; fi
php -r 'print_r(gd_info());'
if [[ $TEST_MODE != asan ]]; then
  for module in imagick redis memcached igbinary msgpack ast ds mongodb yaml; do php scripts/smoke-extension.php "$module"; done
fi
find "$(php-config --extension-dir)" -type f -name '*.so' -print0 | xargs -0 -n1 -P4 ldd >/tmp/links
if grep 'not found' /tmp/links; then exit 1; fi
sudo apt-get check
dpkg-query -W libbrotli1 libbrotli-dev
pid=$(sudo cat "/run/php/php$PHP_VERSION-fpm.pid")
if [[ -s /tmp/previous-master ]]; then
  test "$pid" != "$(cat /tmp/previous-master)"
fi
echo "$pid" > /tmp/previous-master
sudo --preserve-env=PHP_VERSION,ASAN_OPTIONS,UBSAN_OPTIONS,ZEND_DONT_UNLOAD_MODULES,USE_ZEND_ALLOC php -n fpm.php
if [[ -f /tmp/cold.tsv && $TEST_VARIANT == candidate && $TEST_MODE == nts ]]; then
  if grep -qE 'apt-(update|install)' "$PHP_BUILDER_TIMINGS"; then exit 1; fi
fi
