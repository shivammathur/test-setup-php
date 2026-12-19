#!/bin/bash
set -eo pipefail
cmp /tmp/install.sh "$TEST_VARIANT.sh"
php -v
php -r 'exit((PHP_MAJOR_VERSION === 8 && PHP_MINOR_VERSION === 5 && !PHP_ZTS) ? 0 : 1);'
php -m > /tmp/modules 2>&1
if grep -Ei 'warning|error|unable to load' /tmp/modules; then exit 1; fi
sudo php-fpm -t
sudo --preserve-env=PHP_VERSION php -n fpm.php
if [[ ! -f /tmp/first.log ]]; then
  find "$(php-config --extension-dir)" -type f -name '*.so' -print0 | xargs -0 -n1 -P4 ldd > /tmp/links
  if grep 'not found' /tmp/links; then exit 1; fi
  sudo apt-get check
  dpkg-query -W -f='\${Package}\n' | grep -E '(-dev$|^libevent|^libssl|^librdkafka)' | xargs echo DEV
fi
