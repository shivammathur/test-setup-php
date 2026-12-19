#!/usr/bin/env bash
set -euo pipefail
unit=php$PHP_VERSION-fpm
suffix=
if [[ "$(uname -m)" = aarch64 ]]; then suffix=_arm64; fi
debug_suffix=
if [[ "$BUILD" = debug ]]; then debug_suffix=-dbgsym; fi
source /etc/os-release
file="php_$PHP_VERSION-$THREADS$debug_suffix+ubuntu$VERSION_ID$suffix.tar.zst"

fpm() {
  sudo /usr/sbin/php-fpm"$PHP_VERSION" -t
  systemctl is-active "$unit"
  sudo python3 - "$unit" <<'PY'
import socket, sys
with socket.socket(socket.AF_UNIX) as s:
    s.settimeout(3)
    s.connect('/run/php/' + sys.argv[1] + '.sock')
PY
}

runtime() {
  cat reports/first.args
  grep -Fx "$VARIANT.sh $PHP_VERSION $BUILD $THREADS" reports/first.args
  test -f reports/first.ok
  grep 'sudo apt-get check' reports/first.log
  {
    php -v
    php-config --version
    phpize -v
    php-cgi -v
    php-fpm -v
    php -m
  } | tee reports/php.txt
  php -r 'exit(PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION === getenv("PHP_VERSION") && (bool) PHP_ZTS === (getenv("THREADS") === "zts") ? 0 : 1);'
  [[ "$(php-config --version)" = "$PHP_VERSION".* ]]
  [[ "$(phpize -v)" = *"$(php-config --phpapi)"* ]]
  [[ "$(php-cgi -v)" = "PHP $PHP_VERSION".* ]]
  [[ "$(php-fpm -v)" = "PHP $PHP_VERSION".* ]]
  test ! -e /var/lib/dpkg/status-orig
  test ! -e /usr/sbin/merge_status
  fpm
}

packages() {
  bash check-test-packages.sh "$PHP_VERSION" "$IMAGE" success success
  grep -Fx 'broken=false' "reports/$PHP_VERSION-$IMAGE.env"
  apt-get -s install jq >reports/apt-simulation.txt
}

archive() {
  sha256sum "/tmp/$file" | tee reports/archive.sha256
  grep -F "  $file" archives.sha256 | (cd /tmp && sha256sum -c -)
  tar -I zstd -tf "/tmp/$file" >reports/files.txt
  grep -E '(^|/)usr/sbin/merge_status$' reports/files.txt
  grep -E '(^|/)var/lib/dpkg/status-diff$' reports/files.txt
  grep -F "/usr/bin/php$PHP_VERSION" reports/files.txt
  if [[ "$BUILD" = debug ]]; then
    grep -m3 -E '(^|/)usr/lib/debug/.+\.debug$' reports/files.txt
  fi
}

paired() {
  mkdir -p "$RUNNER_TEMP/stage"
  cp "/tmp/$file" "$RUNNER_TEMP/stage/"
  export PHP_UBUNTU_ARCHIVE_DIR="$RUNNER_TEMP/stage"
  local order=(candidate published)
  if [[ "$VARIANT" = published ]]; then order=(published candidate); fi
  for variant in "${order[@]}"; do
    sudo systemctl stop "$unit"
    bash time.sh "local-$variant" "$variant" "$PHP_VERSION" "$BUILD" "$THREADS"
    fpm
  done
  packages
}

"$@"
