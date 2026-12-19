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
  grep 'sudo apt-get check' reports/first.trace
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
  if [[ "$VARIANT" != published ]]; then
    test ! -e "/tmp/$file"
    curl -fsSL --retry 2 -o "/tmp/$file" "https://github.com/shivammathur/php-ubuntu/releases/download/builds/$file"
  fi
  sha256sum "/tmp/$file" | tee reports/archive.sha256
  grep -F "  $file" archives.sha256 | (cd /tmp && sha256sum -c -)
  tar -I zstd -tf "/tmp/$file" >reports/files.txt
  grep -E '(^|/)usr/sbin/merge_status$' reports/files.txt
  tar -I zstd -xOf "/tmp/$file" ./usr/sbin/merge_status | sed 's|/var/lib/dpkg/|./|g' > "$RUNNER_TEMP/reference.py"
  check_status first
  if [[ "$VARIANT" = candidate ]]; then
    test -z "$(sudo find / /run -maxdepth 1 -name '.php-ubuntu.*' -print -quit)"
    grep -F 'sudo tar -I zstd -b 256 -xf - -C /' reports/first.trace
    grep -F 'curl -fsSL https://' reports/first.trace
    for binary in "usr/bin/php$PHP_VERSION" "usr/sbin/php-fpm$PHP_VERSION"; do
      tar -I zstd -xOf "/tmp/$file" "./$binary" | cmp - "/$binary"
    done
  fi
  grep -E '(^|/)var/lib/dpkg/status-diff$' reports/files.txt
  grep -F "/usr/bin/php$PHP_VERSION" reports/files.txt
  if [[ "$BUILD" = debug ]]; then
    grep -m3 -E '(^|/)usr/lib/debug/.+\.debug$' reports/files.txt
  fi
}

repeat() {
  local drop=/etc/systemd/system/$unit.service.d
  sudo mkdir -p "$drop"
  printf '[Service]\nEnvironment=PHP_UBUNTU_RELOAD_TEST=yes\n' | sudo tee "$drop/verify.conf"
  before=$(systemctl show "$unit" --value -p MainPID)
  systemctl show "$unit" -p NeedDaemonReload
  sed -e '1s/$/\n\nset -x/' -e '/releases/d' -e '/^\s*fix_packages\s*$/d' candidate.sh > ci-local.sh
  bash time.sh repeat ci-local "$PHP_VERSION" "$BUILD" "$THREADS"
  ! grep -E 'curl .*https?://|sudo apt-get check|sudo apt --fix-broken' reports/repeat.trace || exit 1
  grep -F "curl -fsSL file:///tmp/$file" reports/repeat.trace
  check_status repeat
  test -z "$(sudo find / /run -maxdepth 1 -name '.php-ubuntu.*' -print -quit)"
  grep 'sudo systemctl daemon-reload' reports/repeat.trace
  fpm
  after=$(systemctl show "$unit" --value -p MainPID)
  [[ "$after" != "$before" ]]
  [[ "$(systemctl show "$unit" -p Environment)" = *PHP_UBUNTU_RELOAD_TEST=yes* ]]
  sudo rm "$drop/verify.conf"
  sudo systemctl daemon-reload
  packages
}

check_status() {
  cp /var/lib/dpkg/status-diff "$RUNNER_TEMP/status-diff"
  (cd "$RUNNER_TEMP" && LC_ALL=C.UTF-8 /usr/bin/python3 reference.py)
  cmp "$RUNNER_TEMP/status-orig" /var/lib/dpkg/status
  printf '%s ' "$1" >>reports/verified-status.txt
  sha256sum /var/lib/dpkg/status >>reports/verified-status.txt
}

build_extension() {
mkdir extension-build
cd extension-build
cat > config.m4 <<'EOF'
PHP_ARG_ENABLE(install_smoke, whether to enable install_smoke, [ --enable-install-smoke Enable install_smoke])
if test "$PHP_INSTALL_SMOKE" != "no"; then
  PHP_NEW_EXTENSION(install_smoke, install_smoke.c, $ext_shared)
fi
EOF
cat > install_smoke.c <<'EOF'
#ifdef HAVE_CONFIG_H
#include "config.h"
#endif
#include "php.h"
zend_module_entry install_smoke_module_entry = {
  STANDARD_MODULE_HEADER, "install_smoke", NULL, NULL, NULL, NULL, NULL, NULL,
  "0.1", STANDARD_MODULE_PROPERTIES
};
#ifdef COMPILE_DL_INSTALL_SMOKE
ZEND_GET_MODULE(install_smoke)
#endif
EOF
{
  phpize
  ./configure --enable-install-smoke --with-php-config="$(command -v php-config)"
  make -j2
  php -d "extension=$PWD/modules/install_smoke.so" -r 'exit(extension_loaded("install_smoke") ? 0 : 1);'
} > ../reports/extension-build.log 2>&1
cp modules/install_smoke.so ../reports/
}

"$@"
