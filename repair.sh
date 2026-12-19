#!/usr/bin/env bash
set -euo pipefail
dir="$RUNNER_TEMP/repair-fixture"
mkdir -p "$dir/DEBIAN"
cat > "$dir/DEBIAN/control" <<EOF
Package: php-ubuntu-repair-fixture
Version: 1.0
Architecture: all
Depends: php-ubuntu-nonexistent-dependency
Maintainer: CI <ci@example.invalid>
Description: Disposable dependency repair fixture
EOF
dpkg-deb --build "$dir" "$dir.deb"
sudo dpkg --unpack "$dir.deb"
sudo systemctl stop "php$PHP_VERSION-fpm"
bash time.sh repair candidate "$PHP_VERSION" "$BUILD" "$THREADS"
grep 'sudo apt --fix-broken install' reports/repair.trace
if [[ "$(dpkg-query -W -f='${db:Status-Abbrev}' php-ubuntu-repair-fixture 2>/dev/null)" = i* ]]; then
  echo 'APT left the broken package in place'
  exit 1
fi
sudo apt-get check
bash validate.sh fpm
bash validate.sh packages
