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
    grep -E '(^|/)usr/lib/debug/.+\.debug$' reports/files.txt | head -n 3 || grep -E '(^|/)usr/lib/debug/' reports/files.txt > /dev/null
  fi
}

repeat() {
  local drop=/etc/systemd/system/$unit.service.d
  sudo mkdir -p "$drop"
  printf '[Service]\nEnvironment=PHP_UBUNTU_RELOAD_TEST=yes\n' | sudo tee "$drop/verify.conf"
  before=$(systemctl show "$unit" --value -p MainPID)
  systemctl show "$unit" -p NeedDaemonReload
  PHP_UBUNTU_ARCHIVE_DIR=/tmp PHP_UBUNTU_SKIP_PACKAGE_REPAIR=true bash time.sh repeat candidate "$PHP_VERSION" "$BUILD" "$THREADS"
  ! grep -E 'sudo curl|sudo apt-get check|sudo apt --fix-broken' reports/repeat.log || exit 1
  grep 'sudo systemctl daemon-reload' reports/repeat.log
  fpm
  after=$(systemctl show "$unit" --value -p MainPID)
  [[ "$after" != "$before" ]]
  [[ "$(systemctl show "$unit" -p Environment)" = *PHP_UBUNTU_RELOAD_TEST=yes* ]]
  sudo rm "$drop/verify.conf"
  sudo systemctl daemon-reload
  packages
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
