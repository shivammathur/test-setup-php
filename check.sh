#!/usr/bin/env bash
set -euo pipefail
trap 'echo "::error::Check failed at line $LINENO in $MODE"; tail -45 /tmp/install.log || true' ERR
action_ms=$(( $(date +%s%3N) - $(cat /tmp/start) ))
echo "Checking $PHP_VERSION $MODE"
cat "$PHP_BUILDER_TIMINGS"
grep -q $'^php-builder\ttotal\t.*\t0$' "$PHP_BUILDER_TIMINGS"
grep -q $'^php-builder\tdownload\t.*\t0$' "$PHP_BUILDER_TIMINGS"
cmp builder/scripts/install.sh /tmp/install.sh
suffix='' arch=''
[[ $MODE = zts-* ]] && suffix=-zts
[[ $MODE = *-asan ]] && suffix+=-asan
[[ $MODE = *-debug ]] && suffix+=-dbgsym
[[ $(uname -m) = aarch64 ]] && arch=_arm64
# shellcheck source=/dev/null
. /etc/os-release
archive="php_$PHP_VERSION$suffix+$ID$VERSION_ID$arch.tar.zst"
digest=$(awk -v file="$archive" '$2==file {print $1}' archives.sha256)
printf '%s  /tmp/%s\n' "$digest" "$archive" | sha256sum -c -
# Check that the activated CLI is the actual binary in this archive.
binary=$(readlink -f "$(command -v php)")
[[ $binary = /usr/bin/php"$PHP_VERSION" ]]
hash=$(tar -I zstd -xOf "/tmp/$archive" "./usr/bin/php$PHP_VERSION" | sha256sum)
printf '%s  %s\n' "${hash%% *}" "$binary" | sha256sum -c -
php -v
php -r 'if (PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION !== getenv("PHP_VERSION") || (bool)PHP_ZTS !== (strpos(getenv("MODE"), "zts-") === 0)) exit(1);'
version=$(php -r 'echo PHP_VERSION;')
[[ $(php-config --version) = "$version" ]]
php -m > /tmp/modules 2>&1
cat /tmp/modules
if grep -Ei 'warning|error|unable to load' /tmp/modules; then exit 1; fi
phpize -v
php-cgi -v
phpdbg -V
pecl -V
dir=$(php-config --extension-dir)
[[ -d $dir && $(php -r 'echo ini_get("extension_dir");') = "$dir" ]]
if [[ $MODE == *-asan ]]; then
  [[ $dir = *-asan ]]
  if [[ $PHP_VERSION = 8.6 || $PHP_VERSION = 8.7 ]]; then
    grep -ixq readline /tmp/modules
    ldd "$dir/readline.so"
  fi
else
  [[ $dir != *-asan ]]
fi
if [[ $MODE = *-debug ]]; then
  [[ -n $(find /usr/lib/debug -type f -name '*.debug' -print -quit) ]]
fi
find "$dir" -type f -name '*.so' -print0 | xargs -0 -n1 -P4 ldd > /tmp/links
if grep 'not found' /tmp/links; then exit 1; fi
modules=$(find "$dir" -type f -name '*.so' | wc -l)
(( modules > 0 ))
php -r 'print_r(gd_info());'
for module in redis memcached igbinary msgpack imagick yaml ast ds mongodb; do
  if grep -iqx "$module" /tmp/modules; then
    php builder/scripts/smoke-extension.php "$module"
    echo " $module"
  fi
done
sudo apt-get check
dpkg-query -W libbrotli1 libbrotli-dev
sudo --preserve-env=ASAN_OPTIONS,UBSAN_OPTIONS,ZEND_DONT_UNLOAD_MODULES,USE_ZEND_ALLOC php-fpm -t
if [[ -d /run/systemd/system ]]; then systemctl is-active "php$PHP_VERSION-fpm"; fi
pid=$(sudo cat "/run/php/php$PHP_VERSION-fpm.pid")
if [[ -s /tmp/previous-pid ]]; then
  [[ $pid != "$(cat /tmp/previous-pid)" ]]
fi
echo "$pid" > /tmp/previous-pid
sudo --preserve-env=PHP_VERSION,ASAN_OPTIONS,UBSAN_OPTIONS,ZEND_DONT_UNLOAD_MODULES,USE_ZEND_ALLOC php -n fpm.php
echo "VERIFIED $archive $version $MODE $modules $action_ms $digest"
