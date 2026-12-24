#!/usr/bin/env bash
set -euo pipefail
label=$1
cd /tmp
cp -a /action /tmp/setup-php
touch "$GITHUB_ENV" "$GITHUB_OUTPUT" "$GITHUB_PATH"
state() {
  for pkg in php8.2-cli php8.2-cgi php8.2-fpm; do
    dpkg-query -W -f='${binary:Package} ${db:Status-Status} ${Version}\n' "$pkg" 2>/dev/null || echo "$pkg absent"
  done
}
extensions=xml,gd,imagick,curl,mysql,bcmath,mbstring
bash /extensions/src/scripts/cache.sh data "$extensions" 8.2 cache-v1
dir=$(cat /tmp/dir)
deps=$(cat /tmp/deps-dir)
[[ $dir == /usr/lib/php/20220829 ]]
if [[ $label != prime ]]; then
  cmp /tmp/key /snapshot/key
  tar -xf /snapshot/deps.tar -C "$deps"
fi
bash /extensions/src/scripts/cache.sh dependencies "$extensions" 8.2
if [[ $label != prime ]]; then
  tar -xf /snapshot/extensions.tar -C "$dir"
  test -s "$dir/gd.so" && test -s "$dir/bcmath.so" || exit 1
  echo "CACHE_HIT $label $(sha256sum /snapshot/extensions.tar | cut -d' ' -f1)"
fi
state | tee /tmp/before
if [[ $label == candidate ]]; then
  sha256sum /usr/bin/php8.2 /usr/bin/php-cgi8.2 /usr/sbin/php-fpm8.2 > /tmp/checksums
fi
offset=$(wc -l < /var/log/dpkg.log)
start=$EPOCHREALTIME
env BASH_ENV=/timing.sh 'INPUT_PHP-VERSION=8.2' 'INPUT_INI-FILE=production' \
  'INPUT_EXTENSIONS=xml, gd, imagick, curl, mysql, bcmath, mbstring' INPUT_COVERAGE=none \
  INPUT_TOOLS=composer 'INPUT_FAIL-FAST=true' node /tmp/setup-php/dist/index.js
end=$EPOCHREALTIME
if [[ $label == prime ]]; then
  cp /tmp/key /snapshot/key
  tar -cf /snapshot/deps.tar -C "$deps" .
  tar -cf /snapshot/extensions.tar -C "$dir" .
fi
state | tee /tmp/after
tail -n +"$((offset+1))" /var/log/dpkg.log | grep -E ' (install|upgrade) php8\.2-(fpm|cgi|cli):' > /tmp/php-dpkg.log || true
cat /tmp/php-dpkg.log
if [[ $label == candidate ]]; then
  test ! -s /tmp/php-dpkg.log
  diff -u /tmp/before /tmp/after
  sha256sum -c /tmp/checksums
fi
php -r 'if (PHP_MAJOR_VERSION != 8 || PHP_MINOR_VERSION != 2) exit(1);
foreach (["xml","gd","imagick","curl","mysqli","pdo_mysql","bcmath","mbstring"] as $ext) {
  if (!extension_loaded($ext)) {echo "Missing $ext\n"; exit(1);}
}
if (extension_loaded("xdebug") || extension_loaded("pcov")) exit(1);'
composer --version
awk -v kind="$label" -v start="$start" -v end="$end" '
$3=="php" {php=$2}
$3=="repository" && !repo {repo=$2}
$3=="apt_install" && repo && !apt {apt=$2}
$3=="switch" && apt && !sw {sw=$2}
$3=="extensions" {ext=$2}
END {
  if (!(php && ext)) exit 1
  if (kind=="baseline" || kind=="prime") {
    if (repo || apt) exit 1
    sw=apt=0
  } else if (!(repo && apt && sw)) exit 1
  printf "TIMES %s total=%.3f php=%.3f apt=%.3f\n",kind,end-start,ext-php,sw-apt
}' /tmp/setup-timing.log
