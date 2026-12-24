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
state | tee /tmp/before
if [[ $label == candidate ]]; then
  sha256sum /usr/bin/php8.2 /usr/bin/php-cgi8.2 /usr/sbin/php-fpm8.2 > /tmp/checksums
fi
offset=$(wc -l < /var/log/dpkg.log)
# Load the timer in the action shell explicitly on Jammy, retaining the script's $0.
mkdir /tmp/measure
cat > /tmp/measure/bash <<'BASH'
#!/bin/bash
if [[ $1 == */src/scripts/run.sh ]]; then
  export PATH=$ORIGINAL_PATH
  exec /bin/bash -c '. /timing.sh; . "$0" "$@"' "$@"
fi
exec /bin/bash "$@"
BASH
chmod +x /tmp/measure/bash
start=$EPOCHREALTIME
env ORIGINAL_PATH="$PATH" PATH="/tmp/measure:$PATH" 'INPUT_PHP-VERSION=8.2' 'INPUT_INI-FILE=production' \
  'INPUT_EXTENSIONS=xml, gd, imagick, curl, mysql, bcmath, mbstring' INPUT_COVERAGE=none \
  INPUT_TOOLS=composer 'INPUT_FAIL-FAST=true' node /tmp/setup-php/dist/index.js
end=$EPOCHREALTIME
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
  if (!(php && repo && apt && sw && ext)) exit 1
  printf "TIMES %s total=%.3f php=%.3f apt=%.3f\n",kind,end-start,ext-php,sw-apt
}' /tmp/setup-timing.log
